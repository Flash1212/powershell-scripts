
param(
    [Parameter(Mandatory = $true)]
    [System.String]$csprojPath,  # Path to the .csproj file
    [Parameter(Mandatory = $false)]
    [System.Boolean]$deployApp,  # Deploy application to Azure
    [Parameter(Mandatory = $false)]
    [System.String]$envFilePath  # Path to the .env file
)

$file = Get-Item $csprojPath
$directory = $file.Directory
$publishDir = Join-Path $directory.FullName "publish"
$zipDestination = Join-Path $directory.FullName "deploy.zip"

if ($deployApp -and -not $envFilePath) {
    throw "The -envFilePath parameter is required when -deployApp is specified."
}

if ($deployApp) {
    try {
        . "$PSScriptRoot\utils.ps1"
        Read-DotEnv -envFilePath $envFilePath
    }
    catch {
        Write-Error "Failed to import utils file: $_"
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
        [System.String]$srcPath
    )

    Invoke-Notice "Deploying application $name to Azure"
    az webapp deploy `
        --name $name `
        --resource-group $resourceGroup `
        --src-path $srcPath `
        --type zip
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

if ($deployApp) {
    
    Deploy-Application `
        -name $env:SITENAME `
        -resourceGroup $env:RESOURCEGROUP `
        -srcPath $zipDestination
}

