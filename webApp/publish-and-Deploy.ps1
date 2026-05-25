
param(
    [Parameter(Mandatory = $true)]
    [System.String]$CsprojPath,  # Path to the .csproj file
    [Parameter(Mandatory = $false)]
    [System.Boolean]$DeployApp,  # Deploy application to Azure
    [Parameter(Mandatory = $false)]
    [System.String]$EnvFilePath,  # Path to the .env file
    [Parameter(Mandatory = $false)]
    [String]$SlotName
)

$file = Get-Item $CsprojPath -ErrorAction SilentlyContinue
if (-not $file -or $file.Extension -ne '.csproj') {
    throw "The specified path '$CsprojPath' is not a valid .csproj file."
}

$directory = $file.Directory
$publishDir = Join-Path $directory.FullName "publish"
$utilsPath = Join-Path $PSScriptRoot '..\az-module\utils.ps1'
$zipDestination = Join-Path $directory.FullName "deploy.zip"

if ($DeployApp -and -not $EnvFilePath) {
    throw "The -EnvFilePath parameter is required when -DeployApp is specified."
}

if ($DeployApp) {
    try {
        . "$utilsPath"
        Read-DotEnv -EnvFilePath $EnvFilePath
    }
    catch {
        throw "Failed to import utils file: $utilsPath"
    }
}

function Invoke-Application-Archive {
    param(
        [Parameter(Mandatory = $true)]
        [System.String]$source,
        [Parameter(Mandatory = $true)]
        [System.String]$destination
    )

    Invoke-Notice "Compressing publish directory: $publishDir -> $zipDestination"
    Compress-Archive `
        -Path $source/* `
        -DestinationPath $destination `
        -Update
}

function Deploy-Application {
    param(
        [Parameter(Mandatory = $true)]
        [System.String]$name,
        [Parameter(Mandatory = $true)]
        [System.String]$resourceGroup,
        [Parameter(Mandatory = $true)]
        [System.String]$srcPath,
        [Parameter(Mandatory = $false)]
        [String]$slotName
    )

    $nmsg = "Deploying application $name to Azure"
    if ($slotName) {
        $nmsg += " ($slotName slot)"
    }
    else {
        $nmsg += " (production slot)"
    }
    Invoke-Notice $nmsg
    $deployArgs = @(
        '--name', $name,
        '--resource-group', $resourceGroup,
        '--src-path', $srcPath,
        '--type', 'zip'
    )
    if ($slotName) {
        $deployArgs += @('--slot', $slotName)
    }

    az webapp deploy @deployArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to deploy application '$name' to Azure. Azure CLI exited with code $LASTEXITCODE."
    }
}

function Publish-Application {
    param(
        [Parameter(Mandatory = $true)]
        [System.String]$projectFile,
        [Parameter(Mandatory = $true)]
        [System.String]$outputDir
    )

    Invoke-Notice "Publishing application to: $publishDir"
    dotnet publish `
        --configuration Release `
        --output $outputDir `
        --property:PublishReadyToRun=true `
        --runtime win-x86 `
        --self-contained `
        $projectFile
}

function Remove-Publish-Dir {
    param(
        [Parameter(Mandatory = $true)]
        [System.String]$directory
    )

    Invoke-Notice "Cleaning up publish directory at: $directory"
    Remove-Item -Recurse -Force $directory
}

function Start-Publish {

    Invoke-Notice "Project file: $($file.FullName)"
    Invoke-Notice "Project directory: $($directory.FullName)"

    if (Test-Path $publishDir) {
        # Clean up the publish directory. If not done dotnet will nest the directory
        # in the existing directory.
        Remove-Publish-Dir -directory $publishDir
    }

    Publish-Application -projectFile $file.FullName -outputDir $publishDir

    if (Test-Path $publishDir) {
        Invoke-Application-Archive -source $publishDir -destination $zipDestination
    }
}

Start-Publish

if ($DeployApp) {

    Deploy-Application `
        -name $env:SITENAME `
        -resourceGroup $env:RESOURCEGROUP `
        -srcPath $zipDestination `
        -slotName $SlotName
}

