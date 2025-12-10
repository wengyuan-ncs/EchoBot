param (
    [String]$Environment = 'D1',
    [String]$App = 'BOT',
    [Parameter(Mandatory)]
    [String]$OrgName,
    [String]$Location,
    [String]$ComponentName = 'EchoBot',
    [String]$MetaDataFileName = 'componentBuild.json'
)

Write-Output "$('-'*50)"
Write-Output $MyInvocation.MyCommand.Source

# ---------------------------------------------------------
# CORRECT REPO ROOT (EchoBot folder)
# Script is located inside: EchoBot/ADF/release-az/
# So repo root is: ../..
# ---------------------------------------------------------
$RepoRoot = Resolve-Path "$PSScriptRoot\..\.."

# Ensure workflow directory exists
$WorkflowFolder = Join-Path $RepoRoot ".github\workflows"
if (!(Test-Path $WorkflowFolder)) {
    New-Item -ItemType Directory -Path $WorkflowFolder -Force | Out-Null
}

# Load Location Lookup
$LocationLookup = Get-Content -Path "$PSScriptRoot\..\bicep\global\region.json" | ConvertFrom-Json
$Prefix = $LocationLookup.$Location.Prefix
$BranchName = git branch --show-current ? git branch --show-current : "main"

# ---------------------------------------------------------
# FIXED FILE COPY LIST
# ---------------------------------------------------------
$filestocopy = @(
    @{
        SourcePath      = "$PSScriptRoot\..\templates\azuredeploy-OrgName.parameters.json"
        DestinationPath = "$PSScriptRoot\..\azuredeploy-${OrgName}.parameters.json"
        TokenstoReplace = $null
    }

    @{
        SourcePath      = "$PSScriptRoot\..\templates\echobot-build-OrgName.yml"
        DestinationPath = "$WorkflowFolder\echobot-build-${OrgName}.yml"
        TokenstoReplace = @(
            @{ Name = '{OrgName}'; Value = $OrgName },
            @{ Name = '{Location}'; Value = $Location },
            @{ Name = '{BranchName}'; Value = $BranchName }
        )
    }

    @{
        SourcePath      = "$PSScriptRoot\..\templates\echobot-infra-OrgName.yml"
        DestinationPath = "$WorkflowFolder\echobot-infra-${OrgName}.yml"
        TokenstoReplace = @(
            @{ Name = '{OrgName}'; Value = $OrgName },
            @{ Name = '{Location}'; Value = $Location },
            @{ Name = '{BranchName}'; Value = $BranchName }
        )
    }
)

# ---------------------------------------------------------
# COPY AND TOKEN REPLACE
# ---------------------------------------------------------
$filestocopy | Foreach {

    # Copy file if it does not exist
    if (!(Test-Path -Path $_.DestinationPath)) {
        Copy-Item -Path $_.SourcePath -Destination $_.DestinationPath -Force
    }

    # Perform token replacements
    $destinationPath = $_.DestinationPath
    $_.TokenstoReplace | ForEach-Object {
        if ($_.Name -and (Test-Path $destinationPath)) {
            ((Get-Content -Path $destinationPath -Raw) -replace $_.Name,$_.Value) | Set-Content -Path $destinationPath
        }
    }
}


# Stage meta data file on storage used for app releases
[String]$SAName = "${Prefix}${OrgName}${App}${Environment}saglobal".tolower()
$Context = New-AzStorageContext -StorageAccountName $SAName -UseConnectedAccount
[String]$ContainerName = 'builds'
$StorageContainerParams = @{
    Container = $ContainerName
    Context   = $Context
}

Write-Verbose -Message "Global SAName:`t`t [$SAName] Container is: [$ContainerName]" -Verbose
if (! (Get-AzStorageContainer @StorageContainerParams -EA 0))
{
    try
    {
        # Create the storage blob Containers
        New-AzStorageContainer @StorageContainerParams -ErrorAction Stop
    }
    catch
    {
        Write-Warning $_
        break
    }
}

if (! (Get-AzStorageBlob @StorageContainerParams -Blob $ComponentName/$MetaDataFileName -EA 0))
{
    try
    {
        # Copy up the metadata file
        $Item = Get-Item -Path $PSScriptRoot\..\templates\$MetaDataFileName
        Set-AzStorageBlobContent @StorageContainerParams -File $item.FullName -Blob $ComponentName/$MetaDataFileName -Verbose -Force
    }
    catch
    {
        Write-Warning $_
        break
    }
}