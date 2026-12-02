# ==============================================================================
# Windows DHCP Full Export – Version 1
# ==============================================================================
# 📝 Note: Developed with AI assistance for efficient data parsing and 
# structured output. Reviewed and validated.
# ==============================================================================


# -----------------------------
# 0. Load Module
# -----------------------------
if (-not (Get-Module -Name DhcpServer -ErrorAction SilentlyContinue)) {
    try { 
        Import-Module DhcpServer -ErrorAction Stop 
    } catch {
        $dhcpModule = Get-Module -ListAvailable | Where-Object { $_.Name -like "*Dhcp*" }
        if ($dhcpModule) { 
            Import-Module $dhcpModule.Name -ErrorAction Stop 
        } else { 
            Write-Error "Error: DHCP Module not found." 
            exit 
        }
    }
}

if (-not (Get-Command Get-DhcpServerv4Scope -ErrorAction SilentlyContinue)) {
    Write-Error "Error: DHCP Cmdlets not available."
    exit
}

Write-Host "Starting DHCP Export (Final - No Lease Column)..." -ForegroundColor Cyan

# -----------------------------
# 1. Configuration
# -----------------------------
$Timestamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$ExportDir = "C:\DHCP_Export"
$ScopeCsvPath = Join-Path $ExportDir "DHCP_Scopes_Options_$Timestamp.csv"
$ResCsvPath   = Join-Path $ExportDir "DHCP_Reservations_$Timestamp.csv"

# Set to "localhost" for local server, or IP/Name for remote
$DhcpServers = @("localhost") 

if (-not (Test-Path $ExportDir)) {
    New-Item -ItemType Directory -Path $ExportDir -Force | Out-Null
}

$FinalScopeData = @()
$FinalResData = @()
$AllUsedOptionIds = [System.Collections.Generic.HashSet[int]]::new()

# DEFINITION OF STANDARD OPTIONS
# Option 51 (Lease Time) is included and provides the lease duration
$StandardOptionIds = @(
    1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 
    22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 
    40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 
    58, 59, 60, 61, 62, 66, 67, 120, 252, 253, 254, 255
)

# -----------------------------
# 2. Helper Functions
# -----------------------------

function Convert-DhcpDataToString {
    param($Data)

    if ($null -eq $Data) { return "" }

    # IMPORTANT: Check for String Array first
    if ($Data -is [System.String[]]) {
        if ($Data.Count -eq 1) {
            return $Data[0].Trim('"')
        } else {
            return ($Data | ForEach-Object { $_.Trim('"') }) -join ", "
        }
    }

    # Case 2: Data is directly a Byte[]
    if ($Data -is [System.Byte[]]) {
        $bytes = $Data
        if ($bytes.Length -eq 4) {
            return "$($bytes[0]).$($bytes[1]).$($bytes[2]).$($bytes[3])"
        } elseif ($bytes.Length -eq 6) {
            return (($bytes | ForEach-Object { $_.ToString("X2") }) -join ":")
        } elseif ($bytes.Length -gt 0) {
            try {
                $str = [System.Text.Encoding]::ASCII.GetString($bytes)
                $clean = $str.TrimEnd([char]0)
                if ($clean) { return $clean }
            } catch {}
            return (($bytes | ForEach-Object { $_.ToString("X2") }) -join " ")
        }
        return ""
    }

    # Case 3: Data is a generic Array (Object[])
    if ($Data -is [System.Array]) {
        $parts = @()
        foreach ($item in $Data) {
            $val = Convert-DhcpDataToString -Data $item
            if ($val) { $parts += $val }
        }
        if ($parts.Count -gt 0) {
            return ($parts -join ", ")
        }
        return ""
    }

    # Case 4: Data is a String
    if ($Data -is [System.String]) {
        return $Data.Trim('"')
    }

    # Fallback
    return $Data.ToString()
}

function Get-ReservationMacAddress {
    param([Object]$ReservationObj)
    
    if (-not $ReservationObj) { return "N/A" }
    
    $macPropertyNames = @('MacAddress', 'MACAddress', 'HardwareAddress', 'Mac', 'Hardware')
    
    foreach ($propName in $macPropertyNames) {
        if ($ReservationObj.PSObject.Properties.Name -contains $propName) {
            $val = $ReservationObj.$propName
            
            if ($val -is [System.Byte[]]) {
                if ($val.Length -eq 6) {
                    return ($val | ForEach-Object { $_.ToString("X2") }) -join ":"
                }
            }
            elseif ($val -is [System.String] -and $val.Length -gt 0) {
                $clean = $val -replace "[:-]", ""
                if ($clean.Length -eq 12) {
                    $parts = @()
                    for ($i = 0; $i -lt 12; $i += 2) {
                        $parts += $clean.Substring($i, 2)
                    }
                    return ($parts -join ":")
                }
            }
        }
    }
    
    # Fallback: Search all String properties for MAC pattern
    foreach ($prop in $ReservationObj.PSObject.Properties) {
        $val = $prop.Value
        if ($val -is [System.String] -and $val.Length -gt 0) {
            if ($val -match '([0-9A-Fa-f]{2}[:-]?){5}[0-9A-Fa-f]{2}') {
                $match = $Matches[0]
                $clean = $match -replace "[:-]", ""
                if ($clean.Length -eq 12) {
                    $parts = @()
                    for ($i = 0; $i -lt 12; $i += 2) {
                        $parts += $clean.Substring($i, 2)
                    }
                    return ($parts -join ":")
                }
            }
        }
    }
    
    return "N/A"
}

# -----------------------------
# 3. Main Logic: Data Collection
# -----------------------------

foreach ($server in $DhcpServers) {
    Write-Host "Processing Server: $server" -ForegroundColor White

    try {
        if ($server -eq "localhost" -or $server -eq "127.0.0.1" -or $server -eq "") {
            $Scopes = Get-DhcpServerv4Scope -ErrorAction Stop
        } else {
            $Scopes = Get-DhcpServerv4Scope -ComputerName $server -ErrorAction Stop
        }
    } catch {
        Write-Warning "Error fetching scopes on ${server}: $($_.Exception.Message)"
        continue
    }

    if (-not $Scopes) { continue }

    foreach ($scope in $Scopes) {
        $scopeId = $scope.ScopeId
        Write-Host "  Processing Scope: $scopeId ($($scope.Name))" -ForegroundColor Gray

        $ScopeOptions = @()
        try {
            if ($server -eq "localhost" -or $server -eq "127.0.0.1" -or $server -eq "") {
                $ScopeOptions = Get-DhcpServerv4OptionValue -ScopeId $scopeId -ErrorAction Stop
            } else {
                $ScopeOptions = Get-DhcpServerv4OptionValue -ComputerName $server -ScopeId $scopeId -ErrorAction Stop
            }
        } catch {
            Write-Verbose "No options or error for Scope ${scopeId}: $($_.Exception.Message)"
            $ScopeOptions = @()
        }

        $ScopeOptDict = @{}
        $NonStandardIds = @()

        if ($ScopeOptions) {
            foreach ($opt in $ScopeOptions) {
                $optId = [int]$opt.OptionId
                $decodedValue = Convert-DhcpDataToString -Data $opt.Data
                
                if (-not $decodedValue -and $opt.PSObject.Properties.Name -contains 'Value') {
                     $decodedValue = Convert-DhcpDataToString -Data $opt.Value
                }

                [void]$AllUsedOptionIds.Add($optId)
                
                if ($StandardOptionIds -contains $optId) {
                    if ($decodedValue) {
                        $ScopeOptDict[$optId] = $decodedValue
                    } else {
                        $ScopeOptDict[$optId] = "N/A"
                    }
                } else {
                    $NonStandardIds += $optId
                }
            }
        }

        # Standard Columns (Gateway, DNS, Domain)
        $Gateway = "N/A"; $DNSServers = "N/A"; $DomainName = "N/A"
        if ($ScopeOptDict.ContainsKey(3) -and $ScopeOptDict[3] -ne "N/A") { $Gateway = $ScopeOptDict[3] }
        if ($ScopeOptDict.ContainsKey(6) -and $ScopeOptDict[6] -ne "N/A") { $DNSServers = $ScopeOptDict[6] }
        if ($ScopeOptDict.ContainsKey(15) -and $ScopeOptDict[15] -ne "N/A") { $DomainName = $ScopeOptDict[15] }

        # RESERVATIONS
        $Reservations = $null
        try {
            if ($server -eq "localhost" -or $server -eq "127.0.0.1" -or $server -eq "") {
                $Reservations = Get-DhcpServerv4Reservation -ScopeId $scopeId -ErrorAction SilentlyContinue
            } else {
                $Reservations = Get-DhcpServerv4Reservation -ComputerName $server -ScopeId $scopeId -ErrorAction SilentlyContinue
            }
        } catch {
            Write-Verbose "Error fetching reservations for Scope ${scopeId}: $($_.Exception.Message)"
        }

        if ($Reservations) {
            foreach ($res in $Reservations) {
                $macAddr = Get-ReservationMacAddress -ReservationObj $res
                
                $resName = "N/A"
                $nameProps = @('ClientName', 'Name', 'HostName', 'ComputerName')
                foreach ($nP in $nameProps) {
                    if ($res.PSObject.Properties.Name -contains $nP) {
                        $val = $res.$nP
                        if ($val -and $val.ToString().Length -gt 0 -and $val.ToString() -ne "N/A") {
                            $resName = $val.ToString()
                            break
                        }
                    }
                }
                
                $desc = ""
                if ($res.PSObject.Properties.Name -contains 'Description') {
                    $desc = $res.Description
                }

                $FinalResData += [PSCustomObject]@{
                    Server           = $server
                    ScopeId          = $scope.ScopeId
                    ScopeName        = $scope.Name
                    IpAddress        = $res.IpAddress
                    MacAddress       = $macAddr
                    ClientName       = $resName
                    Description      = $desc
                    IsActive         = $res.IsActive
                }
            }
        }

        # NOTE: No Lease Duration extraction needed as Opt_51 is used
        $FinalScopeData += [PSCustomObject]@{
            Server            = $server
            ScopeId           = $scope.ScopeId
            ScopeName         = $scope.Name
            State             = $scope.State.ToString()
            SubnetMask        = $scope.SubnetMask
            StartRange        = $scope.StartRange
            EndRange          = $scope.EndRange
            Gateway           = $Gateway
            DNSServers        = $DNSServers
            DomainName        = $DomainName
            OptDict           = $ScopeOptDict
            NonStandardIds    = ($NonStandardIds -join ", ")
        }
    }
}

# -----------------------------
# 4. CSV Construction
# -----------------------------
# Only Standard Options that were actually found in the system will be created as columns
$SortedOptionIds = $AllUsedOptionIds | Where-Object { $StandardOptionIds -contains $_ } | Sort-Object
Write-Host "Standard Options in CSV: $($SortedOptionIds -join ', ')" -ForegroundColor Cyan

$CsvScopeData = @()

foreach ($scopeObj in $FinalScopeData) {
    $row = [ordered]@{
        Server            = $scopeObj.Server
        ScopeId           = $scopeObj.ScopeId
        ScopeName         = $scopeObj.ScopeName
        State             = $scopeObj.State
        SubnetMask        = $scopeObj.SubnetMask
        StartRange        = $scopeObj.StartRange
        EndRange          = $scopeObj.EndRange
        Gateway           = $scopeObj.Gateway
        DNSServers        = $scopeObj.DNSServers
        DomainName        = $scopeObj.DomainName
    }

    $dict = $scopeObj.OptDict
    if ($dict) {
        foreach ($optId in $SortedOptionIds) {
            $colName = "Opt_" + $optId
            if ($dict.ContainsKey($optId)) {
                $row[$colName] = $dict[$optId]
            } else {
                $row[$colName] = "N/A"
            }
        }
    } else {
        foreach ($optId in $SortedOptionIds) {
            $colName = "Opt_" + $optId
            $row[$colName] = "N/A"
        }
    }
    
    # Bonus: List of Custom Option IDs, if any
    $row['Custom_Option_Ids'] = $scopeObj.NonStandardIds

    $CsvScopeData += [PSCustomObject]$row
}

# -----------------------------
# 5. Export
# -----------------------------
if ($CsvScopeData.Count -gt 0) {
    $CsvScopeData | Export-Csv -Path $ScopeCsvPath -NoTypeInformation -Encoding UTF8
    Write-Host "✅ Scopes exported to: $ScopeCsvPath" -ForegroundColor Green
} else {
    Write-Warning "No scopes found."
}

if ($FinalResData.Count -gt 0) {
    $FinalResData | Export-Csv -Path $ResCsvPath -NoTypeInformation -Encoding UTF8
    Write-Host "✅ Reservations exported to: $ResCsvPath" -ForegroundColor Green
} else {
    Write-Host "ℹ️ No reservations found." -ForegroundColor Yellow
}

Write-Host "Export finished." -ForegroundColor Cyan
