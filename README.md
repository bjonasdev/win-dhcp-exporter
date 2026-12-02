# win-dhcp-exporter
Export all required data from the Windows Server DHCP role to CSV files.

# 🌐 DHCP Scope & Options Export Tool

A robust PowerShell script to audit and export detailed DHCP configuration, including Scopes, Options, and Reservations, into clean CSV files.

## 📋 Overview

This tool iterates through all configured DHCP Scopes on a specified server (or the local host) and extracts:
1.  **Scope Properties**: Name, State, Subnet Mask, IP Range.
2.  **DHCP Options**: Dynamic detection of standard RFC options (Gateway, DNS, Domain, Lease Time, etc.) with automatic data decoding (IPs, MACs, Strings).
3.  **Reservations**: Static IP reservations with MAC addresses and client names.

The output is structured into two CSV files, optimized for import into Excel, Power BI, or other auditing tools.

## 🚀 Requirements

- **OS**: Windows Server (2012 R2+) or Windows 10/11.
- **Module**: `DhcpServer` PowerShell module must be installed.
- **Permissions**: The script must be run as **Administrator** on the DHCP server or with sufficient rights to query the DHCP service remotely.

> 💡 **Note:** If running remotely, ensure that **WinRM** or **WMI** is enabled on the target DHCP server.

## 📂 Usage

1.  **Configure Servers**: Edit line `18` to specify your DHCP servers.
    ```powershell
    # Local execution
    $DhcpServers = @("localhost")
    
    # Remote execution example
    # $DhcpServers = @("DHCP01.corp.local", "192.168.1.10")
    ```

2.  **Run the Script**:
    ```powershell
    .\DHCP_Export.ps1
    ```

3.  **Output Location**:
    By default, results are saved to `C:\DHCP_Export\`.
    - `DHCP_Scopes_Options_<Timestamp>.csv`
    - `DHCP_Reservations_<Timestamp>.csv`

## 📊 Output Format

### 1. Scopes & Options (`DHCP_Scopes_Options_*.csv`)

This file contains one row per DHCP Scope. It includes a dynamic set of columns for the most common DHCP Options.

| Column Name | Description |
| :--- | :--- |
| `Server` | The DHCP server name/IP. |
| `ScopeId` | The network ID (e.g., `10.62.2.0`). |
| `ScopeName` | The descriptive name of the scope. |
| `State` | Active/Disabled. |
| `SubnetMask` | The subnet mask. |
| `StartRange` / `EndRange` | The IP allocation pool. |
| `Gateway` | **Option 3** (Router). |
| `DNSServers` | **Option 6** (DNS Servers). |
| `DomainName` | **Option 15** (Domain Name). |
| `Opt_<ID>` | Dynamic columns for other standard options (e.g., `Opt_51` for Lease Time, `Opt_43` for Vendor Info). |
| `Custom_Option_Ids` | A list of non-standard Option IDs configured on this scope (for audit visibility). |

> **💡 Data Decoding:**
> The script automatically decodes raw byte data into human-readable formats:
> - **IPv4**: `192.168.1.1`
> - **MAC**: `AA:BB:CC:DD:EE:FF`
> - **Strings**: `corp.local`
> - **Arrays**: Multiple IPs/DNS servers are joined with commas.

### 2. Reservations (`DHCP_Reservations_*.csv`)

This file lists all static IP reservations.

| Column Name | Description |
| :--- | :--- |
| `Server` | The DHCP server name/IP. |
| `ScopeId` | The network ID. |
| `IpAddress` | The reserved IP address. |
| `MacAddress` | The physical MAC address (normalized). |
| `ClientName` | The host name if available. |
| `Description` | Any description field set on the reservation. |
| `IsActive` | Whether the reservation is currently active. |

## ⚙️ Configuration

### Standard Options Filter
The script only exports columns for "Standard" options to keep the CSV readable. You can customize this list in the **Configuration** section:

```powershell
$StandardOptionIds = @(
    1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 
    22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 
    40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 
    58, 59, 60, 61, 62, 66, 67, 120, 252, 253, 254, 255
)
```

## 📄 License

MIT License. Use freely for internal auditing purposes.

---
*⚙️ Development Note: This script was developed with the assistance of AI tools (LLM) for initial structuring and logic refinement, followed by manual review and testing.*

