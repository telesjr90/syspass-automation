$script:SyspassRequestId = 1

function Invoke-SyspassRpc {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Url,
        [Parameter(Mandatory = $true)]
        [string]$Method,
        [hashtable]$Params
    )

    if (-not $Params) {
        $Params = @{}
    }

    $payload = @{
        jsonrpc = '2.0'
        method  = $Method
        params  = $Params
        id      = $script:SyspassRequestId
    }
    $script:SyspassRequestId++

    $body = $payload | ConvertTo-Json -Depth 6

    try {
        $response = Invoke-RestMethod -Method Post -Uri $Url -Body $body -ContentType 'application/json'
    } catch {
        throw "RPC call failed for ${Method}: $($_.Exception.Message)"
    }

    if ($null -eq $response) {
        throw "RPC call failed for ${Method}: empty response"
    }

    if ($null -ne $response.error) {
        $code = $response.error.code
        $message = $response.error.message
        throw "RPC error ($code) for ${Method}: $message"
    }

    if ($null -ne $response.result -and $null -ne $response.result.resultCode) {
        if ($response.result.resultCode -ne 0) {
            $message = $response.result.resultMessage
            if (-not $message) {
                $message = 'Unknown API error'
            }
            throw "API error for ${Method}: $message"
        }
    }

    return $response
}
