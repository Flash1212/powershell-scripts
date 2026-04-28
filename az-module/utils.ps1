
function Invoke-Notice {
    param(
        [Parameter(Mandatory = $true)]
        [System.String]$message
    )

    Write-Host "NOTICE: " -ForegroundColor blue -NoNewline
    Write-Host $message
}


# Best performance for PowerShell 7.2+
function Read-DotEnv {
    [Parameter(Mandatory = $true)]
    [System.String]$EnvFilePath

    switch -File $EnvFilePath {
        default {
            # Split by the first '=' found
            $name, $value = $_.Trim() -split '=', 2
            # Filter out empty names and comment lines
            if ($name -and $name[0] -ne '#') {
                Set-Item "Env:$name" $value
                Invoke-Notice "Loaded Env: $name=$value"
            }
        }
    }
}

