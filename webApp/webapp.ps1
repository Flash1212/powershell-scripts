
<#
.SYNOPSIS
    This program will create or destroy an Azure App and its related resources.
.DESCRIPTION
    This program creates an Azure Web App and its various components based on the configuration in the .env file. It can also delete all of those resources when they are no longer needed.
    When creating resources, it will create:
    - log-analytics workspace
    - app-insights component with workfspace attached
    - app service plan
    - web application with app insights agent configured
    When destroying resources, it will delete the resource group, thus deleting all resources contained within it.
.PARAMETER Action
    The action to perform, either 'create' or 'destroy'.
.PARAMETER EnvFilePath
    The path to the .env file containing the necessary configuration for creating or destroying the resources.
.EXAMPLE
    .\webapp.ps1 -Action create -EnvFilePath "C:\path\to\.env"
    This command will create the Azure Web App and its related resources based on the configuration specified in the .env file at "C:\path\to\.env".
.EXAMPLE
    .\webapp.ps1 -Action destroy -EnvFilePath "C:\path\to\.env"
    This command will delete the resource group and all contained resources based on the configuration specified in the .env file at "C:\path\to\.env".
.NOTES
    Ensure that the .env file contains all required fields before running the script:
    - SUBSCRIPTION: The Azure subscription to use.
    - RESOURCEGROUP: The resource group to create the web app in.
    - LOCATION: The location of the resource group.
    - PLANNAME: The name of the app service plan.
    - PLANSKU: The SKU of the app service plan.
    - SITENAME: The name of the web application.
    - IS_LINUX: Flag indicating if the web app is for Linux (1 for true, 0 for false).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('create', 'destroy')]
    [String]$Action,
    [AllowEmptyString()]
    [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
    [String]$EnvFilePath,
    [Parameter(ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
    [String]$EnvFileContent
)

begin {
    $inputContent = @()
    $inputPath = $null
}

process {

    if (-not $EnvFilePath -and -not $EnvFileContent) {
        Write-Debug "Skipping empty input from pipeline. No EnvFilePath or EnvFileContent provided."
        return
    }

    if (Test-Path -Path $EnvFilePath) {
        $inputPath = $EnvFilePath
    }
    else {
        $parts = $EnvFileContent -split '=', 2
        if ($parts.Count -ne 2 -or [string]::IsNullOrWhiteSpace($parts[0]) -or [string]::IsNullOrWhiteSpace($parts[1])) {
            throw "Invalid EnvFileContent format ('$EnvFileContent'). Expected 'KEY=VALUE' pairs."
        }
        $inputContent += $EnvFileContent
    }

    # Validate that both content and path are not provided simultaneously
    if ($inputContent.Count -gt 0 -and $inputPath) {
        throw "Input content and path are mutually exclusive. Please provide only one."
    }
}

end {

    if ($inputContent) {
        $tmpFilePath = [System.IO.Path]::GetTempFileName()
        Set-Content -Path $tmpFilePath -Value $inputContent -Force
        $EnvFilePath = $tmpFilePath
    }
    elseif ($inputPath) {
        $EnvFilePath = $inputPath
    }
    else {
        throw "No valid input provided. Please provide either -EnvFileContent or -EnvFilePath."
    }

    Import-Module (Join-Path $PSScriptRoot '..\az-module\az-library.psm1') -Force

    function Ask {
        param(
            [Parameter(Mandatory = $true)]
            [String]$question
        )

        $response = Read-Host "$question (y/n)"
        return $response -eq 'y'
    }

    function Deploy-WebAppResources {

        $requiredEnvs = @(
            "IS_LINUX",
            "LOCATION",
            "PLANNAME",
            "PLANSKU",
            "RESOURCEGROUP",
            "SITENAME",
            "SUBSCRIPTION"
        )
        foreach ($envVar in $requiredEnvs) {
            $envItem = Get-Item "Env:$envVar" -ErrorAction SilentlyContinue
            if (-not $envItem -or -not $envItem.Value) {
                throw "Required environment variable '$envVar' is not set."
            }
        }

        $AppInsightsName = "${env:SITENAME}-Insights"
        $AppName = $env:SITENAME
        $Linux = $env:IS_LINUX
        $Location = $env:LOCATION
        $PlanName = $env:PLANNAME
        $PlanSku = $env:PLANSKU
        $ResourceGroup = $env:RESOURCEGROUP
        $SecondarySlotName = $env:SECONDARY_SLOTNAME
        $Subscription = $env:SUBSCRIPTION
        $WorkspaceName = "${env:SITENAME}-workspace"

        Confirm-AzLogin `
            -Subscription $Subscription

        az group create `
            --name $ResourceGroup `
            --location $Location

        if ($LASTEXITCODE -ne 0) {
            throw "Failed to create resource group '$ResourceGroup' in location '$Location'. Azure CLI exited with code $LASTEXITCODE."
        }

        New-WebApp `
            -AppInsightsName $AppInsightsName `
            -AppName $AppName `
            -Linux $Linux `
            -Location $Location `
            -PlanName $PlanName `
            -PlanSku $PlanSku `
            -ResourceGroup $ResourceGroup `
            -WorkspaceName $WorkspaceName

        if ($SecondarySlotName) {
            Invoke-Notice "Creating secondary deployment slot: $SecondarySlotName for web app: $AppName"
            az webapp deployment slot create `
                --name $AppName `
                --resource-group $ResourceGroup `
                --configuration-source $AppName `
                --slot $SecondarySlotName
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to create deployment slot '$SecondarySlotName' for web app '$AppName'. Azure CLI exited with code $LASTEXITCODE."
            }
        }
    }

    function Remove-WebAppResources {

        $requiredEnvs = @(
            "RESOURCEGROUP",
            "SUBSCRIPTION"
        )
        foreach ($envVar in $requiredEnvs) {
            $envItem = Get-Item "Env:$envVar" -ErrorAction SilentlyContinue
            if (-not $envItem -or -not $envItem.Value) {
                throw "Required environment variable '$envVar' is not set."
            }
        }

        $ResourceGroup = $env:RESOURCEGROUP
        $Subscription = $env:SUBSCRIPTION

        Confirm-AzLogin `
            -Subscription $Subscription

        az group delete `
            --name $ResourceGroup `
            --yes

        if ($LASTEXITCODE -ne 0) {
            throw "Failed to delete resource group '$ResourceGroup' in subscription $Subscription. Azure CLI exited with code $LASTEXITCODE."
        }
    }

    try {
        . (Join-Path $PSScriptRoot '..\az-module\utils.ps1')
    }
    catch {
        throw "Failed to import utils file: $_"
    }

    Read-DotEnv -EnvFilePath $EnvFilePath
    if (-not (Ask "This action will $Action the web app resources defined by the above ENV specs. Do you want to continue?")) {
        throw "Action cancelled by user."
    }

    switch ($Action.ToLower()) {
        'create' {
            Invoke-Notice "Creating web app resources defined in $EnvFilePath"
            Deploy-WebAppResources -EnvFilePath $EnvFilePath
        }
        'destroy' {
            Invoke-Notice "Destroying web app resources defined in $EnvFilePath"
            Remove-WebAppResources -EnvFilePath $EnvFilePath
        }
        default {
            throw "Invalid action specified. Use 'create' or 'destroy'."
        }
    }
}
