
param(
    [Parameter(Mandatory = $false)]
    [System.String]$EnvFilePath,  # Path to the .env file
    [Parameter(Mandatory = $false)]
    [switch]$Help
)

Import-Module (Join-Path $PSScriptRoot '..\az-module\az-library.psm1')

if ($Help) {
    Write-Host "This program will create an Azure App Service Plan, Web App & App Insights based on the configuration in the .env file"
    Write-Host ""
    Write-Host "Fields expected in the .env file:"
    Write-Host "  - SUBSCRIPTION: The Azure subscription to use"
    Write-Host "  - RESOURCEGROUP: The resource group to create the web app in"
    Write-Host "  - LOCATION: The location of the resource group"
    Write-Host "  - PLANNAME: The name of the app service plan"
    Write-Host "  - PLANSKU: The SKU of the app service plan"
    Write-Host "  - SITENAME: The name of the web application"
    Write-Host "  - IS_LINUX: Flag indicating if the web app is for Linux (1 for true, 0 for false)"
    Write-Host ""
    Write-Host "Usage: $PSCommandName [-EnvFilePath <path>] [-Help]"
    Write-Host "  -EnvFilePath (string): Path to the .env file"
    Write-Host "  -Help: Show this help message"
    return
}

try {
    . (Join-Path $PSScriptRoot '..\az-module\utils.ps1')
}
catch {
    throw "Failed to import utils file: $_"
}

Read-DotEnv -EnvFilePath $EnvFilePath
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
