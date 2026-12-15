
param(
    [string]$BaseUrl = "http://localhost:5080"
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Data

$connectionString = $env:ConnectionStrings__DefaultConnection

if ([string]::IsNullOrWhiteSpace($connectionString)) {
    throw "ConnectionStrings__DefaultConnection is not configured."
}

$Api = "$($BaseUrl.TrimEnd('/'))/api/myofficeacpd"

$RunId = [Guid]::NewGuid().ToString("N").Substring(0, 12)

$script:Passed = 0

# ========================================
# Assertion
# ========================================

function Assert-Equal {
    param($Actual, $Expected, [string]$Message)

    if ($Actual -cne $Expected) {
        throw "$Message | Expected: $Expected | Actual: $Actual"
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message)

    if (-not $Condition) {
        throw $Message
    }
}

function Pass {
    param([string]$Message)

    $script:Passed++

    Write-Host "[PASS] $Message" -ForegroundColor Green
}

# ========================================
# HTTP Helper
# ========================================

function Invoke-Api {
    param(
        [string]$Method,
        [string]$Url,
        $Body = $null,
        [string]$Key = ""
    )

    $headers = @{}

    if ($Key -ne "") {
        $headers["Idempotency-Key"] = $Key
    }

    $parameters = @{
        Method          = $Method
        Uri             = $Url
        Headers         = $headers
        UseBasicParsing = $true
        ErrorAction     = "Stop"
        TimeoutSec      = 30
    }

    if ($null -ne $Body) {
        $parameters["ContentType"] = "application/json"

        $parameters["Body"] = (
            $Body | ConvertTo-Json -Depth 10 -Compress
        )
    }

    try {
        $response = Invoke-WebRequest @parameters

        $status = [int]$response.StatusCode
        $content = $response.Content
        $location = $response.Headers["Location"]
    }
    catch {
    $errorResponse = $_.Exception.Response

    if ($null -eq $errorResponse) {
        throw
    }

    $status = [int]$errorResponse.StatusCode
    $content = $_.ErrorDetails.Message
    $location = $null

    if ([string]::IsNullOrWhiteSpace($content)) {
        $stream = $errorResponse.GetResponseStream()

        if ($null -ne $stream) {
            $reader = New-Object System.IO.StreamReader($stream)

            try {
                $content = $reader.ReadToEnd()
            }
            finally {
                $reader.Dispose()
            }
        }
    }

    Write-Host "[HTTP $status] $content" -ForegroundColor Yellow
}

    $data = $null

    if (-not [string]::IsNullOrWhiteSpace($content)) {
        try {
            $data = ConvertFrom-Json -InputObject $content
        }
        catch {
            $data = $null
        }
    }

    return [PSCustomObject]@{
        Status   = $status
        Data     = $data
        Content  = $content
        Location = $location
    }
}

function Assert-Status {
    param($Response, [int]$Expected)

    Assert-Equal `
        $Response.Status `
        $Expected `
        "HTTP status mismatch"

    if ($Expected -ge 400) {
        Assert-True `
            (-not [string]::IsNullOrWhiteSpace(
                $Response.Data.message
            )) `
            "Error response must contain message"
    }
}

function Assert-Account {
    param($Account, $Id, $Name, $Email)

    Assert-Equal $Account.id $Id "Account ID mismatch"
    Assert-Equal $Account.name $Name "Name mismatch"
    Assert-Equal $Account.email $Email "Email mismatch"
}

# ========================================
# SQL Server Helper
# ========================================

function Invoke-Sql {
    param(
        [string]$Sql,
        [hashtable]$Parameters = @{},
        [switch]$NonQuery
    )

    $connection = New-Object `
        System.Data.SqlClient.SqlConnection `
        $connectionString

    try {
        $connection.Open()

        $command = $connection.CreateCommand()
        $command.CommandText = $Sql
        $command.CommandTimeout = 30

        foreach ($key in $Parameters.Keys) {
            [void]$command.Parameters.AddWithValue(
                "@$key",
                $Parameters[$key]
            )
        }

        if ($NonQuery) {
            [void]$command.ExecuteNonQuery()
            return
        }

        $adapter = New-Object `
            System.Data.SqlClient.SqlDataAdapter `
            $command

        $table = New-Object System.Data.DataTable

        [void]$adapter.Fill($table)

        foreach ($row in $table.Rows) {
            Write-Output $row
        }
    }
    finally {
        $connection.Dispose()
    }
}

function Get-AccountRow {
    param([string]$Id)

    Invoke-Sql `
        -Sql "SELECT * FROM dbo.MyOffice_ACPD WHERE ACPD_SID = @Id" `
        -Parameters @{ Id = $Id }
}

function Get-KeyCount {
    param([string]$Key)

    $row = Invoke-Sql `
        -Sql "SELECT COUNT(*) AS Total FROM dbo.AccountIdempotencyKeys WHERE IdempotencyKey = @Key" `
        -Parameters @{ Key = $Key }

    return [int]$row.Total
}

function Get-AccountCount {
    param([string]$Name)

    $row = Invoke-Sql `
        -Sql "SELECT COUNT(*) AS Total FROM dbo.MyOffice_ACPD WHERE ACPD_Cname = @Name" `
        -Parameters @{ Name = $Name }

    return [int]$row.Total
}

function Get-Logs {
    param([string]$Id)

    Invoke-Sql `
        -Sql "SELECT * FROM dbo.AccountChangeLogs WHERE AccountId = @Id ORDER BY LogId" `
        -Parameters @{ Id = $Id }
}

function Assert-Ids {
    param($Response, [string[]]$ExpectedIds)

    Assert-Status $Response 200

    Assert-True `
        ($Response.Content.TrimStart().StartsWith("[")) `
        "List response must be a JSON array"

    $actualIds = @(
        $Response.Data |
            Where-Object { $null -ne $_ } |
            ForEach-Object { $_.id }
    )

    Assert-Equal `
        $actualIds.Count `
        $ExpectedIds.Count `
        "List count mismatch"

    foreach ($id in $ExpectedIds) {
        Assert-True `
            ($actualIds -ccontains $id) `
            "Expected account missing: $id"
    }
}

# ========================================
# Test Data
# ========================================

$key1 = "test-$RunId-01"
$key2 = "test-$RunId-02"

$name1 = "User-$RunId"
$email1 = "$RunId@example.com"

$newName = "Updated-$RunId"
$newEmail = "$RunId@updated.example"

$constraintName = "CK_TestRollback_$RunId"
$failureName = "Rollback-$RunId"

Write-Host "Run ID: $RunId" -ForegroundColor Cyan
Write-Host "API: $Api" -ForegroundColor Cyan

try {

    # ====================================
    # 1. Create + Location GET
    # ====================================

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key $key1 `
        -Body @{
            name  = "  $name1  "
            email = "  $email1  "
        }

    Assert-Status $r 201

    $id = $r.Data.id

    Assert-True `
        ($id -cmatch '^[A-Z0-9]{20}$') `
        "Invalid generated ID"

    Assert-Account $r.Data $id $name1 $email1

    Assert-True `
        (-not [string]::IsNullOrWhiteSpace($r.Location)) `
        "Location header is missing"

    $location = [Uri]::new(
        [Uri]"$BaseUrl/",
        [string]$r.Location
    )

    Assert-Equal `
        $location.AbsolutePath `
        "/api/myofficeacpd/$id" `
        "Location path mismatch"

    $r = Invoke-Api -Method GET -Url $location.AbsoluteUri

    Assert-Status $r 200
    Assert-Account $r.Data $id $name1 $email1

    $db = Get-AccountRow $id

    Assert-Equal $db.ACPD_Cname $name1 "SQL name mismatch"
    Assert-Equal $db.ACPD_Email $email1 "SQL email mismatch"

    Assert-Equal (Get-KeyCount $key1) 1 "Key count"

    Pass "Create and Location GET"

    # ====================================
    # 2. Idempotency replay
    # ====================================

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key $key1 `
        -Body ([ordered]@{
            email = " $email1 "
            name  = $name1
        })

    Assert-Status $r 200
    Assert-Account $r.Data $id $name1 $email1

    Assert-Equal (Get-AccountCount $name1) 1 "Duplicate account"
    Assert-Equal (Get-KeyCount $key1) 1 "Duplicate key"

    Pass "Idempotency replay"

    # ====================================
    # 3. Same key, different content
    # ====================================

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key $key1 `
        -Body @{
            name  = "Conflict-$RunId"
            email = $email1
        }

    Assert-Status $r 409

    $db = Get-AccountRow $id

    Assert-Equal $db.ACPD_Cname $name1 "Conflict changed name"
    Assert-Equal $db.ACPD_Email $email1 "Conflict changed email"

    Assert-Equal (Get-AccountCount $name1) 1 "Account count"
    Assert-Equal (Get-AccountCount "Conflict-$RunId") 0 "Conflict inserted data"
    Assert-Equal (Get-KeyCount $key1) 1 "Key count"

    Pass "Idempotency conflict"

    # ====================================
    # 4. Invalid email, then retry
    # ====================================

    $name2 = "Retry-$RunId"

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key $key2 `
        -Body @{
            name  = $name2
            email = "invalid-email"
        }

    Assert-Status $r 400

    Assert-Equal (Get-KeyCount $key2) 0 "Invalid request consumed key"
    Assert-Equal (Get-AccountCount $name2) 0 "Invalid request inserted account"

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key $key2 `
        -Body @{
            name  = $name2
            email = "retry-$RunId@example.com"
        }

    Assert-Status $r 201
    Assert-Equal (Get-KeyCount $key2) 1 "Retry key count"
    Assert-Equal (Get-AccountCount $name2) 1 "Retry account count"

    Pass "Invalid email and corrected retry"

    # ====================================
    # 5. Missing or invalid key
    # ====================================

    $invalidName = "InvalidKey-$RunId"

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Body @{
            name  = $invalidName
            email = $email1
        }

    Assert-Status $r 400

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key "invalid key!" `
        -Body @{
            name  = $invalidName
            email = $email1
        }

    Assert-Status $r 400

    Assert-Equal (Get-AccountCount $invalidName) 0 "Invalid key inserted data"

    Pass "Missing and invalid key"

    # ====================================
    # 6. Update + GET
    # ====================================

    $r = Invoke-Api `
        -Method PUT `
        -Url "$Api/$id" `
        -Body @{
            name  = $newName
            email = $newEmail
        }

    Assert-Status $r 200
    Assert-Account $r.Data $id $newName $newEmail

    $r = Invoke-Api -Method GET -Url "$Api/$id"

    Assert-Status $r 200
    Assert-Account $r.Data $id $newName $newEmail

    Pass "Update and GET"

    # ====================================
    # 7. Same-value PUT + change log
    # ====================================

    $r = Invoke-Api `
        -Method PUT `
        -Url "$Api/$id" `
        -Body @{
            name  = $newName
            email = $newEmail
        }

    Assert-Status $r 200
    Assert-Account $r.Data $id $newName $newEmail

    $logs = @(Get-Logs $id)

    Assert-Equal $logs.Count 1 "Change log count"

    Assert-Equal $logs[0].OldName $name1 "OldName"
    Assert-Equal $logs[0].NewName $newName "NewName"
    Assert-Equal $logs[0].OldEmail $email1 "OldEmail"
    Assert-Equal $logs[0].NewEmail $newEmail "NewEmail"

    Assert-True `
        ($logs[0].ChangedAt -is [DateTime]) `
        "ChangedAt is missing"

    $db = Get-AccountRow $id

    Assert-Equal $db.ACPD_Cname $newName "Updated SQL name"
    Assert-Equal $db.ACPD_Email $newEmail "Updated SQL email"

    Pass "Same-value PUT and change log"

    # ====================================
    # 8. Invalid PUT
    # ====================================

    $r = Invoke-Api `
        -Method PUT `
        -Url "$Api/$id" `
        -Body @{
            name = "Invalid update"
        }

    Assert-Status $r 400

    $r = Invoke-Api -Method GET -Url "$Api/$id"

    Assert-Status $r 200
    Assert-Account $r.Data $id $newName $newEmail

    $db = Get-AccountRow $id

    Assert-Equal $db.ACPD_Cname $newName "Invalid PUT changed name"
    Assert-Equal $db.ACPD_Email $newEmail "Invalid PUT changed email"

    Assert-Equal @(Get-Logs $id).Count 1 "Invalid PUT created log"

    Pass "Invalid PUT preserves data"

    # ====================================
    # 9. Replay after update
    # ====================================

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key $key1 `
        -Body @{
            name  = $name1
            email = $email1
        }

    Assert-Status $r 200
    Assert-Account $r.Data $id $newName $newEmail

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key $key1 `
        -Body @{
            name  = $newName
            email = $newEmail
        }

    Assert-Status $r 409

    Pass "Replay compares original content"

    # ====================================
    # 10. List filters
    # ====================================

    $nameToken = "Lin-$RunId"
    $emailToken = "office-$RunId"

    # A: name only
    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key "test-$RunId-A" `
        -Body @{
            name  = "$nameToken-A"
            email = "a-$RunId@example.com"
        }

    Assert-Status $r 201
    $idA = $r.Data.id

    # B: email only
    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key "test-$RunId-B" `
        -Body @{
            name  = "Chen-$RunId-B"
            email = "b@$emailToken.example"
        }

    Assert-Status $r 201
    $idB = $r.Data.id

    # C: both
    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key "test-$RunId-C" `
        -Body @{
            name  = "$nameToken-C"
            email = "c@$emailToken.example"
        }

    Assert-Status $r 201
    $idC = $r.Data.id

    # Unfiltered: compare with actual SQL rows
    $r = Invoke-Api -Method GET -Url $Api

    $activeIds = @(
        Invoke-Sql -Sql "
            SELECT ACPD_SID
            FROM dbo.MyOffice_ACPD
            WHERE IsDeleted = 0
        " | ForEach-Object { $_.ACPD_SID }
    )

    Assert-Ids $r $activeIds

    # Name only, lowercase and whitespace
    $queryName = [Uri]::EscapeDataString(
        " $($nameToken.ToLowerInvariant()) "
    )

    $r = Invoke-Api `
        -Method GET `
        -Url "${Api}?name=$queryName"

    Assert-Ids $r @($idA, $idC)

    # Email only, uppercase
    $queryEmail = [Uri]::EscapeDataString(
        $emailToken.ToUpperInvariant()
    )

    $r = Invoke-Api `
        -Method GET `
        -Url "${Api}?email=$queryEmail"

    Assert-Ids $r @($idB, $idC)

    # AND
    $r = Invoke-Api `
        -Method GET `
        -Url "${Api}?name=$queryName&email=$queryEmail"

    Assert-Ids $r @($idC)

    # No match
    $r = Invoke-Api `
        -Method GET `
        -Url "${Api}?name=NoMatch-$RunId"

    Assert-Ids $r @()

    # Literal wildcard character
    $r = Invoke-Api `
        -Method GET `
        -Url "${Api}?name=$queryName%25"

    Assert-Ids $r @()

    Pass "List and combined filters"

    # ====================================
    # 11. Transaction rollback
    # ====================================

    $before = Get-AccountRow $id

    $beforeLogCount = @(Get-Logs $id).Count

    $constraintAdded = $false

    try {

        # Generated names contain only safe ASCII characters.
        # Reject only this test account and test name.

        $addConstraintSql = @"
ALTER TABLE dbo.AccountChangeLogs
ADD CONSTRAINT [$constraintName]
CHECK (
    AccountId <> '$id'
    OR NewName <> N'$failureName'
);
"@

        Invoke-Sql `
            -Sql $addConstraintSql `
            -NonQuery

        $constraintAdded = $true

        # Valid input, but change log INSERT must fail.
        $r = Invoke-Api `
            -Method PUT `
            -Url "$Api/$id" `
            -Body @{
                name  = $failureName
                email = "rollback-$RunId@example.com"
            }

        Assert-Status $r 500

        Assert-Equal `
            $r.Data.message `
            "Internal server error." `
            "Unexpected public error"

        # Each SQL helper creates a fresh connection.
        $after = Get-AccountRow $id

        Assert-Equal `
            $after.ACPD_Cname `
            $before.ACPD_Cname `
            "Rollback failed: name changed"

        Assert-Equal `
            $after.ACPD_Email `
            $before.ACPD_Email `
            "Rollback failed: email changed"

        Assert-Equal `
            @(Get-Logs $id).Count `
            $beforeLogCount `
            "Rollback failed: log count changed"

        Pass "Transaction rollback"

    }
    finally {

        if ($constraintAdded) {

            Invoke-Sql `
                -Sql "ALTER TABLE dbo.AccountChangeLogs DROP CONSTRAINT [$constraintName]" `
                -NonQuery

            Write-Host `
                "Temporary CHECK constraint removed." `
                -ForegroundColor Cyan
        }
    }

    # ====================================
    # 12. Delete + 404
    # ====================================

    $r = Invoke-Api -Method DELETE -Url "$Api/$id"

    Assert-Status $r 204

    Assert-True `
        ([string]::IsNullOrEmpty($r.Content)) `
        "DELETE 204 must have empty body"

    $r = Invoke-Api -Method GET -Url "$Api/$id"

    Assert-Status $r 404

    $r = Invoke-Api `
        -Method PUT `
        -Url "$Api/$id" `
        -Body @{
            name  = $newName
            email = $newEmail
        }

    Assert-Status $r 404

    $r = Invoke-Api -Method DELETE -Url "$Api/$id"

    Assert-Status $r 404

    $r = Invoke-Api -Method GET -Url $Api

    Assert-Status $r 200

    $ids = @($r.Data | ForEach-Object { $_.id })

    Assert-True `
        ($ids -cnotcontains $id) `
        "Deleted account appears in list"

    $db = Get-AccountRow $id

    Assert-Equal ([int]$db.IsDeleted) 1 "Soft delete failed"

    Pass "Delete and subsequent 404"

    # ====================================
    # 13. Replay after delete
    # ====================================

    $r = Invoke-Api `
        -Method POST `
        -Url $Api `
        -Key $key1 `
        -Body @{
            name  = $name1
            email = $email1
        }

    Assert-Status $r 409

    Assert-Equal (Get-KeyCount $key1) 1 "Original key lost"

    $db = Get-AccountRow $id

    Assert-Equal ([int]$db.IsDeleted) 1 "Account recreated"

    $r = Invoke-Api -Method GET -Url $Api

    Assert-Status $r 200

    $ids = @($r.Data | ForEach-Object { $_.id })

    Assert-True `
        ($ids -cnotcontains $id) `
        "Deleted account reappeared"

    Pass "Replay after delete"

    # ====================================
    # Result
    # ====================================

    Write-Host ""
    Write-Host "====================================" -ForegroundColor Green
    Write-Host "ALL TEST GROUPS PASSED: $script:Passed" -ForegroundColor Green
    Write-Host "Run ID: $RunId" -ForegroundColor Green
    Write-Host "====================================" -ForegroundColor Green

    exit 0
}
catch {
    Write-Host ""
    Write-Host "[FAIL] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Passed groups: $script:Passed"
    Write-Host "Run ID: $RunId"
    Write-Host $_.ScriptStackTrace

    exit 1
}
