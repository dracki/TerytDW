# Testy TerytClient.cs na lokalnej atrapie uslugi. Nie lacza sie z GUS.
$ErrorActionPreference = 'Stop'
$url = 'http://localhost:18790/Terytws1.svc/'
$password = 'a&b<c'
$folder = Join-Path ([IO.Path]::GetTempPath()) ('teryt-' + [guid]::NewGuid())
Add-Type -Path (Join-Path (Split-Path $PSScriptRoot) 'ssis\script\TerytClient.cs') `
    -ReferencedAssemblies System.Xml, System.IO.Compression

function Assert-That([bool] $Condition, [string] $Name) {
    if (-not $Condition) { throw "BLAD: $Name" }
    Write-Host "  ok  $Name"
}
function Get-Failure([scriptblock] $Action) {
    try { & $Action | Out-Null } catch { return $_.Exception.ToString() }
    return $null
}

# Atrapa: rok w DataStanu wybiera scenariusz.
$job = Start-Job -ArgumentList $url, $password {
    param($url, $password)
    Add-Type -AssemblyName System.IO.Compression
    function New-Zip([hashtable] $Files) {
        $ms = New-Object IO.MemoryStream
        $zip = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Create, $true)
        foreach ($name in $Files.Keys) {
            $s = $zip.CreateEntry($name).Open()
            $b = [Text.Encoding]::UTF8.GetBytes($Files[$name])
            $s.Write($b, 0, $b.Length); $s.Dispose()
        }
        $zip.Dispose()
        [Convert]::ToBase64String($ms.ToArray())
    }
    $l = New-Object Net.HttpListener
    $l.Prefixes.Add($url); $l.Start()
    'READY'
    while ($true) {
        $c = $l.GetContext()
        if ($c.Request.HttpMethod -eq 'GET') { $c.Response.Close(); break }
        [xml] $req = (New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)).ReadToEnd()
        $date = $req.SelectSingleNode("//*[local-name()='DataStanu']").InnerText
        $pw = $req.SelectSingleNode("//*[local-name()='Password']").InnerText
        $body = ''
        if ($pw -cne $password) {
            $c.Response.StatusCode = 500; $body = "<faultstring>odrzucono haslo $pw</faultstring>"
        }
        elseif ($date -eq '2025-01-01T00:00:00') {
            $body = '<plik_zawartosc>' + (New-Zip @{ '..\zly.csv' = "WOJ;NAZWA`r`n02;X`r`n"; 'a.xml' = '<x/>' }) + '</plik_zawartosc>'
        }
        elseif ($date -eq '2024-01-01T00:00:00') {
            $body = '<plik_zawartosc>' + (New-Zip @{ 'a.xml' = '<x/>' }) + '</plik_zawartosc>'
        }
        $o = [Text.Encoding]::UTF8.GetBytes("<E>$body</E>")
        $c.Response.ContentType = 'text/xml; charset=utf-8'
        $c.Response.OutputStream.Write($o, 0, $o.Length); $c.Response.Close()
    }
}
try {
    $deadline = (Get-Date).AddSeconds(30)
    while (-not ((Receive-Job $job -Keep) -contains 'READY')) {
        if ((Get-Date) -gt $deadline) { throw 'Atrapa nie wystartowala.' }
        Start-Sleep -Milliseconds 200
    }
    $d2025 = [datetime] '2025-01-01'

    $path = [TerytClient]::DownloadTerc($url, 'mock', $password, $d2025, $folder)
    Assert-That ($path -eq (Join-Path $folder 'TERC_2025-01-01.csv')) 'wlasna nazwa pliku, nazwa z ZIP ignorowana'
    Assert-That ([IO.File]::ReadAllText($path) -ceq "WOJ;NAZWA`r`n02;X`r`n") 'tresc CSV bez zmian, haslo ze znakami XML dziala'
    Assert-That (@(Get-ChildItem $folder).Count -eq 1) 'zapisany tylko CSV'

    [IO.File]::WriteAllText($path, 'stara, znacznie dluzsza tresc pliku z poprzedniego pobrania')
    [void] [TerytClient]::DownloadTerc($url, 'mock', $password, $d2025, $folder)
    Assert-That ([IO.File]::ReadAllText($path) -ceq "WOJ;NAZWA`r`n02;X`r`n") 'istniejacy plik nadpisany'

    $e = Get-Failure { [TerytClient]::DownloadTerc($url, 'mock', 'tajne&haslo', $d2025, $folder) }
    Assert-That ($e -like '*odrzucono haslo*') 'blad zawiera odpowiedz serwera'
    Assert-That ($e -notlike '*tajne*') 'blad nie zawiera hasla'

    $e = Get-Failure { [TerytClient]::DownloadTerc($url, 'mock', $password, [datetime] '2024-01-01', $folder) }
    Assert-That ($e -like '*CSV*') 'ZIP bez CSV to blad'
    $e = Get-Failure { [TerytClient]::DownloadTerc($url, 'mock', $password, [datetime] '2023-01-01', $folder) }
    Assert-That ($e -like '*plik_zawartosc*') 'odpowiedz bez pliku to blad'
    Assert-That (@(Get-ChildItem $folder).Count -eq 1) 'po bledach nie zostaja pliki'
    Write-Host 'OK: testy klienta przeszly.'
}
finally {
    # Remove-Job zawisa na blokujacym GetContext, wiec atrapa konczy sie sama po zadaniu GET.
    try { Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 5 | Out-Null } catch { }
    Wait-Job $job -Timeout 10 | Out-Null
    Remove-Job $job -Force
    if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
}
