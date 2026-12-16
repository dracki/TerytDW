# Sprawdza logowanie do TERYT ws1 i pobiera katalog TERC (wojewodztwa, powiaty, gminy).
param(
    [Parameter(Mandatory)] [string] $User,
    [Parameter(Mandatory)] [string] $Password,
    [string] $Url = 'https://uslugaterytws1test.stat.gov.pl/Terytws1.svc',
    [string] $OutDir,
    [ValidatePattern('^\d{4}-\d{2}-\d{2}$')] [string] $StateDate  # domyslnie aktualny stan
)
# PS 5.1: $PSScriptRoot bywa puste w wartosciach domyslnych param() przy -File.
if (-not $OutDir) { $OutDir = Join-Path $PSScriptRoot 'teryt-test' }
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Invoke-Teryt([string] $Operation, [string] $Arguments = '') {
    $now = [DateTime]::UtcNow
    $created = $now.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    $expires = $now.AddMinutes(5).ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    $u = [Security.SecurityElement]::Escape($User)
    $p = [Security.SecurityElement]::Escape($Password)
    $action = "http://tempuri.org/ITerytWs1/$Operation"
    $envelope = @"
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" xmlns:a="http://www.w3.org/2005/08/addressing" xmlns:u="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
<s:Header>
<a:Action s:mustUnderstand="1">$action</a:Action>
<a:MessageID>urn:uuid:$([guid]::NewGuid())</a:MessageID>
<a:ReplyTo><a:Address>http://www.w3.org/2005/08/addressing/anonymous</a:Address></a:ReplyTo>
<a:To s:mustUnderstand="1">$Url</a:To>
<o:Security s:mustUnderstand="1" xmlns:o="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd">
<u:Timestamp u:Id="_0"><u:Created>$created</u:Created><u:Expires>$expires</u:Expires></u:Timestamp>
<o:UsernameToken u:Id="_1"><o:Username>$u</o:Username><o:Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordText">$p</o:Password></o:UsernameToken>
</o:Security>
</s:Header>
<s:Body><$Operation xmlns="http://tempuri.org/">$Arguments</$Operation></s:Body>
</s:Envelope>
"@
    try {
        $response = Invoke-WebRequest -Uri $Url -Method Post -UseBasicParsing -TimeoutSec 120 `
            -ContentType 'text/xml; charset=utf-8' -Headers @{ SOAPAction = "`"$action`"" } `
            -Body ([Text.Encoding]::UTF8.GetBytes($envelope))
    }
    catch {
        # Tresc bledu SOAP jest w odpowiedzi HTTP 500.
        $message = $_.Exception.Message
        $detail = ''
        if ($_.Exception.Response -is [Net.HttpWebResponse]) {
            $stream = $_.Exception.Response.GetResponseStream()
            if ($stream.CanSeek) { $stream.Position = 0 }
            $detail = (New-Object IO.StreamReader($stream)).ReadToEnd()
        }
        throw "$Operation nie powiodlo sie: $message $detail"
    }
    [xml] $response.Content
}

function Get-Text([xml] $Xml, [string] $Name) {
    $node = $Xml.SelectSingleNode("//*[local-name()='$Name']")
    if ($null -eq $node -or -not $node.InnerText) { throw "Brak pola $Name w odpowiedzi: $($Xml.OuterXml)" }
    $node.InnerText
}

$loggedIn = Get-Text (Invoke-Teryt 'CzyZalogowany') 'CzyZalogowanyResult'
Write-Host "Zalogowany: $loggedIn"
if ($loggedIn -ne 'true') { throw 'Logowanie odrzucone.' }

$states = (Invoke-Teryt 'PobierzListeStanowTerc').SelectNodes("//*[local-name()='string']") | ForEach-Object { $_.InnerText }
Write-Host "Dostepne stany TERC ($(@($states).Count)): $($states -join ', ')"

if (-not $StateDate) {
    $StateDate = (Get-Text (Invoke-Teryt 'PobierzDateAktualnegoKatTerc') 'PobierzDateAktualnegoKatTercResult').Substring(0, 10)
}
Write-Host "Pobierany stan TERC: $StateDate"

$file = Invoke-Teryt 'PobierzKatalogTERC' "<DataStanu>${stateDate}T00:00:00</DataStanu>"
$bytes = [Convert]::FromBase64String((Get-Text $file 'plik_zawartosc'))

New-Item -ItemType Directory -Force $OutDir | Out-Null
# Wlasna nazwa pliku: nazwy z serwera nie uzywamy jako sciezki.
$isZip = $bytes.Length -gt 1 -and $bytes[0] -eq 0x50 -and $bytes[1] -eq 0x4B
$path = Join-Path $OutDir ("TERC_$stateDate" + $(if ($isZip) { '.zip' } else { '.xml' }))
[IO.File]::WriteAllBytes($path, $bytes)
Write-Host "Nazwa z serwera: $(Get-Text $file 'nazwa_pliku')"
Write-Host "Zapisano: $path ($($bytes.Length) B)"

if ($isZip) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($path)
    try { $zip.Entries | ForEach-Object { Write-Host "  w archiwum: $($_.FullName) ($($_.Length) B)" } }
    finally { $zip.Dispose() }
}
Write-Host 'OK: logowanie i pobieranie pliku dzialaja.'
