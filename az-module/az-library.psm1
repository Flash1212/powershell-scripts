. "$PSScriptRoot\utils.ps1"

function Confirm-AzLogin {
    <#
    .SYNOPSIS
        Logs user into az cli and sets subscription
    .DESCRIPTION
        A function to ensure user is logged in to the az cli. If not it will log
        them in. Sets the default subscription to the one provided.
    .PARAMETER Subscription
        The Azure subscription to set as current.
    .EXAMPLE
        Confirm-AzLogin
    #>
    param(
        [Parameter(Mandatory = $true)]
        [String]$Subscription
    )
    $azAccount = az account show --output json 2>$null
    if (-not $azAccount) {
        Invoke-Notice "Not logged in to Azure CLI. Logging in now..."
        az login
    }

    Invoke-Notice "Setting default subscription to: $Subscription"
    az account set --subscription $Subscription
}

function New-WebApp {
    <#
    .SYNOPSIS
        Creates a web application and its various components.
    .DESCRIPTION
        This function creates:
        - log-analytics workspace
        - app-insights component with workfspace attached
        - app service plan
        - web application with app insights agent configured
    .PARAMETER AppInsightsName
        The name of the application insights resource to create.
    .PARAMETER AppName
        The name of the web application to create.
    .PARAMETER Linux
        Flag indicating if the web app is for Linux (1 for true, 0 for false).
    .PARAMETER Location
        The location of the resource group to create.
    .PARAMETER PlanName
        The name of the app service plan to create.
    .PARAMETER PlanSku
        The SKU of the app service plan to create.
    .PARAMETER ResourceGroup
        The resource group to create the web app in.
    .PARAMETER WorkspaceName
        The name of the log analytics workspace to create.
    .EXAMPLE
        New-WebApp -AppInsightsName "myapp-insights" -AppName "myapp" -Linux 0 -Location "centralus" -PlanName "myapp-plan" -PlanSku "P1v3" -ResourceGroup "myapp-rg" -WorkspaceName "myapp-workspace"
    .OUTPUTS
        The output of the az webapp create command which is the details of the created web application
    #>
    param(
        [Parameter(Mandatory = $true)]
        [String]$AppInsightsName,
        [Parameter(Mandatory = $true)]
        [String]$AppName,
        [Parameter(Mandatory = $true)]
        [String]$Linux,
        [Parameter(Mandatory = $true)]
        [String]$Location,
        [Parameter(Mandatory = $true)]
        [String]$PlanName,
        [Parameter(Mandatory = $true)]
        [String]$PlanSku,
        [Parameter(Mandatory = $true)]
        [String]$ResourceGroup,
        [Parameter(Mandatory = $true)]
        [String]$WorkspaceName

    )

    Invoke-Notice "Creating log analytics workspace: $WorkspaceName in resource group: $ResourceGroup"
    $WorkspaceId = az monitor log-analytics workspace create `
        --name $WorkspaceName `
        --location $Location `
        --resource-group $ResourceGroup `
        --output tsv `
        --query id
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to create log analytics workspace '$WorkspaceName' in resource group '$ResourceGroup'. Azure CLI exited with code $LASTEXITCODE."
    }

    Invoke-Notice "Creating application insights: $AppInsightsName in resource group: $ResourceGroup"
    $AppInsightConnectionString = az monitor app-insights component create `
        --app $AppInsightsName `
        --application-type web `
        --location $Location `
        --query 'connectionString' `
        --output 'tsv' `
        --resource-group $ResourceGroup `
        --workspace $WorkspaceId
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to create application insights '$AppInsightsName' in resource group '$ResourceGroup'. Azure CLI exited with code $LASTEXITCODE."
    }

    Invoke-Notice "Creating App Service Plan: $PlanName in resource group: $ResourceGroup with SKU: $PlanSku"
    $servicePlanArgs = @(
        '--name', $PlanName,
        '--location', $Location,
        '--sku', $PlanSku,
        '--resource-group', $ResourceGroup,
        '--output', 'tsv',
        '--query', 'id'
    )
    if ($Linux -eq 1) { $servicePlanArgs += '--is-linux' }
    $PlanId = az appservice plan create @servicePlanArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to create app service plan '$PlanName' in resource group '$ResourceGroup'. Azure CLI exited with code $LASTEXITCODE."
    }

    Invoke-Notice "Creating Web App: $AppName in App Svc Plan: $PlanName with App Insights: $AppInsightsName"
    $AppInsightsAgentExtVer = '~2'
    if ($Linux -eq 1) { $AppInsightsAgentExtVer = '~3' }
    $WebApp = az webapp create `
        --name $AppName `
        --plan $PlanId `
        --resource-group $ResourceGroup
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to create web app '$AppName' in app service plan '$PlanName'. Azure CLI exited with code $LASTEXITCODE."
    }

    $appSettingsArgs = @(
        "APPLICATIONINSIGHTS_AGENT_EXTENSION_VERSION=$AppInsightsAgentExtVer",
        "APPLICATIONINSIGHTS_CONNECTION_STRING=$AppInsightConnectionString"
    )

    Invoke-Notice "Configuring web application settings for Application Insights agent"
    az webapp config appsettings set `
        --resource-group $ResourceGroup `
        --name $AppName `
        --settings @appSettingsArgs `
        --output none
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to configure web app '$AppName' application settings for Application Insights. Azure CLI exited with code $LASTEXITCODE."
    }

    return $WebApp
}

Export-ModuleMember -Function @(
    'Confirm-AzLogin'
    'New-WebApp'
)
