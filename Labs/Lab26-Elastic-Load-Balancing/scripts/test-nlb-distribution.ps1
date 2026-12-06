# Repeatable version of the captured test; supply the two current NLB public IPs.
param([Parameter(Mandatory=$true)][string[]]$IPs)
foreach ($IP in $IPs) {
    Write-Host "`nTesting NLB endpoint: $IP" -ForegroundColor Cyan
    1..20 | ForEach-Object {
        $Result = curl.exe -s --max-time 5 "http://$IP/" |
            Select-String "Web Server [AB]"
        Write-Host "Request $_ : $Result"
    }
}
