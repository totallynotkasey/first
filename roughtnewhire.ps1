# Import modules
Import-Module
ActiveDirectory 
Import-Module AzureAD 
Import-Module MSOnline 
Import-Module ExchangeOnlineManagement

# Connect to cloud services 
Connect-AzureAD
Connect-MsolService 
Connect-ExchangeOnline -UserPrincipalName admin@dailybugle.com

# Load configuration $Config = Get-Content ".\config.json" | ConvertFrom-Json 
$Sku = $Config.M365License
$Domain = $Config.PrimaryUPNSuffix 
$OUPath = $Config.DefaultOU

# specify CSV file path 
$CSVPath = "C:\Automation\Input\NewHires.csv"

# Load new hires from CSV  
try { $NewHires = Import-Csv -Path $CSVPath -ErrorAction Stop Write-Host "✅ Loaded $($NewHires.Count) new hire records" }
catch { throw "❌ Failed to load CSV: $_"} 

# Validate CSV data
foreach ($user in $NewHires)
{
  try
    {
      if (-not $user.FirstName -or -not $user.LastName -or -not $user.Title)
    { 
      throw "Missing required field(s) in record: $($user | ConvertTo-Json)" 
    }
    } 
}

# Construct username
$sam = ($user.FirstName + $user.LastName).ToLower()
$UPN = "$sam@$Domain"

# Create AD Account New-ADUser -Name "$($user.FirstName) $($user.LastName)"
-GivenName $user.FirstName 
-Surname $user.LastName 
-SamAccountName $sam 
-UserPrincipalName $UPN 
-Title $user.Title
-Department $user.Department
-Path $OUPath
-AccountPassword (ConvertTo-SecureString "TempPassw0rd!" -AsPlainText -Force)
-Enabled $true

#Sync AD 
Start-ADSyncSyncCycle -PolicyType Delta

$retry = 0
while ($retry -lt 5)
{ 
  $cloudUser = Get-AzureADUser -ObjectId $UPN -ErrorAction SilentlyContinue if ($cloudUser) { break } Start-Sleep -Seconds ([math]::Pow(2,$retry)) $retry++ #retries sync for 5 times 
} 
if (-not $cloudUser) 
{ 
  throw "Azure AD sync failed for $UPN" 
} 
  catch 
{ 
Write-Log "Error processing $UPN $($_.Exception.Message)" "ERROR" 
}

#Assign License
Set-MsolUserLicense -UserPrincipalName $UPN -AddLicenses $Sku 
Start-Sleep 10
if (-not (Get-MsolUser -UserPrincipalName $UPN).Licenses) 
{
  throw "License assignment failed for $UPN" 
}
Write-Host "✅ License assigned for $UPN"
