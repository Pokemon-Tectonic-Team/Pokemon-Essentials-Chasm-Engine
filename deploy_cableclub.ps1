# deploy_cableclub.ps1
param(
    [switch]$UploadOnly,
    [switch]$RestartOnly,
    [switch]$Status,
    [switch]$Live
)

$SERVER_IP = "YOUR_IP_HERE"
$SERVER_USER = "YOUR_USER_HERE"
$SSH_KEY = if ($env:SSH_PRIVATE_KEY) {
    # Create a temporary file for the SSH key
    $tempKeyPath = [System.IO.Path]::GetTempFileName()
    Set-Content -Path $tempKeyPath -Value $env:SSH_PRIVATE_KEY
    # Return the path to the temporary file
    $tempKeyPath
} else {
    # Use the existing local path when running locally
    "$env:USERPROFILE\.ssh\cable_club_key"
}
$ENV_SUFFIX = if ($Live) { "live" } else { "dev" }
$REMOTE_HOME = "/home/$SERVER_USER/$ENV_SUFFIX"
$SERVICE_NAME = "cableclub-$ENV_SUFFIX"
$DEV_PORT = 9998
$LIVE_PORT = 9999
$SERVER_PORT = if ($Live) { $LIVE_PORT } else { $DEV_PORT }

# List of specific PBS files to copy
$PBS_FILES = @(
    "abilities.txt",
    "abilities_new.txt",
	"moves.txt",
	"moves_new.txt",
	"moves_primeval.txt",
	"items.txt",
	"pokemon_server.txt"
)

function Send-Files {
    Write-Host "Uploading Cable Club server files..." -ForegroundColor Green
    
    $sshOpts = "-o StrictHostKeyChecking=accept-new"

    # Upload main server file, patching in the port for this environment
    # so it never has to be hand-edited and kept in sync with -Live
    Write-Host "  Uploading cable_club_v19.py (port $SERVER_PORT)..." -ForegroundColor Yellow
    # Read and write as UTF-8 without a BOM explicitly: Windows PowerShell 5.1's
    # Get-Content/Set-Content default to the ANSI code page and would mangle
    # any non-ASCII text in the server file
    # (.NET resolves relative paths against its own working directory, not $PWD)
    $serverFilePath = (Resolve-Path ".\cable_club_v19.py").Path
    $serverFileContent = [System.IO.File]::ReadAllText($serverFilePath)
    $portPattern = '(?m)^PORT\s*=\s*\d+'
    if (-not [regex]::IsMatch($serverFileContent, $portPattern)) {
        Write-Host "Could not find the PORT line in cable_club_v19.py to patch!" -ForegroundColor Red
        exit 1
    }
    $patchedServerFileContent = [regex]::Replace($serverFileContent, $portPattern, "PORT = $SERVER_PORT")
    $tempServerFile = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tempServerFile, $patchedServerFileContent, (New-Object System.Text.UTF8Encoding $false))
        & scp $sshOpts -i $SSH_KEY $tempServerFile "${SERVER_USER}@${SERVER_IP}:${REMOTE_HOME}/cable_club_v19.py"
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Failed to upload main server file!" -ForegroundColor Red
            exit 1
        }
    } finally {
        Remove-Item -Path $tempServerFile -Force
    }
    
    # Upload specific PBS files
    Write-Host "  Uploading PBS files..." -ForegroundColor Yellow
    foreach ($file in $PBS_FILES) {
        Write-Host "    Uploading PBS/$file..." -ForegroundColor Gray
        & scp $sshOpts -i $SSH_KEY ".\PBS\$file" "${SERVER_USER}@${SERVER_IP}:${REMOTE_HOME}/PBS/"
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Failed to upload PBS/$file!" -ForegroundColor Red
            exit 1
        }
    }
    
    # Remove and re-upload OnlinePresets folder
    Write-Host "  Updating OnlinePresets folder..." -ForegroundColor Yellow
    
    # Remove existing OnlinePresets folder
    Write-Host "    Removing existing OnlinePresets folder..." -ForegroundColor Gray
    & ssh $sshOpts -i $SSH_KEY "${SERVER_USER}@${SERVER_IP}" "rm -rf ${REMOTE_HOME}/OnlinePresets"
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Failed to remove existing OnlinePresets folder!" -ForegroundColor Red
        exit 1
    }
    
    # Upload fresh OnlinePresets folder
    Write-Host "    Uploading new OnlinePresets folder..." -ForegroundColor Gray
    & scp $sshOpts -i $SSH_KEY -r ".\OnlinePresets" "${SERVER_USER}@${SERVER_IP}:${REMOTE_HOME}/"
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Failed to upload OnlinePresets folder!" -ForegroundColor Red
        exit 1
    }
    
    Write-Host "  All files uploaded successfully!" -ForegroundColor Green
}

function Restart-Server {
    Write-Host "Restarting Cable Club server..." -ForegroundColor Green
    & ssh $sshOpts -i $SSH_KEY "${SERVER_USER}@${SERVER_IP}" "sudo systemctl restart $SERVICE_NAME"
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Restart failed!" -ForegroundColor Red
        exit 1
    }
    Write-Host "Server restarted successfully!" -ForegroundColor Green
}

function Get-ServerStatus {
    Write-Host "Checking Cable Club server status..." -ForegroundColor Yellow
    $status = & ssh $sshOpts -i $SSH_KEY "${SERVER_USER}@${SERVER_IP}" "sudo systemctl is-active $SERVICE_NAME"
    
    if ($status -eq "active") {
        Write-Host "Cable Club server is running" -ForegroundColor Green
    } else {
        Write-Host "Cable Club server is not running (Status: $status)" -ForegroundColor Red
    }
    
    # Show recent logs
    Write-Host "Recent logs:" -ForegroundColor Yellow
    & ssh $sshOpts -i $SSH_KEY "${SERVER_USER}@${SERVER_IP}" "sudo journalctl -u $SERVICE_NAME --no-pager -n 5"
}

# Add cleanup at the end of your script
function Cleanup {
    # Remove the temporary key file if we created one
    if ($env:SSH_PRIVATE_KEY -and (Test-Path $SSH_KEY)) {
        Remove-Item -Path $SSH_KEY -Force
    }
}

# Main execution
if ($Status) {
    Get-ServerStatus
} elseif ($RestartOnly) {
    Restart-Server
    Get-ServerStatus
} elseif ($UploadOnly) {
    Send-Files
} else {
    Send-Files
    Restart-Server
    Get-ServerStatus
}

Cleanup