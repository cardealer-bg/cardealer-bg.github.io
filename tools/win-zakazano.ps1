# CAR DEALER: automatska provera oglasa na ovom Windows racunaru, bez GitHub runnera
# (za racunare gde Windows zastita blokira runner). Zakazani zadatak svaka 2 sata od 07 do 21h;
# ako je neki drugi racunar vec proverio oglase u poslednjih ~1.5 sat, ovaj preskace.
# Pokretanje: otvorite PowerShell i nalepite:
#   irm https://cardealer-bg.github.io/tools/win-zakazano.ps1 | iex
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$DIR  = Join-Path $env:USERPROFILE 'cardealer-provera'
$REPO = 'https://github.com/cardealer-bg/cardealer-bg.github.io'
function Say($t) { Write-Host ''; Write-Host $t -ForegroundColor Cyan }
function Refresh-Path { $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User') }
function Has-Python { try { & python -c "import sys; sys.exit(0 if sys.version_info >= (3,9) else 1)" 2>$null; return ($LASTEXITCODE -eq 0) } catch { return $false } }
function WG($id, $extra) { winget install -e --id $id --silent --accept-package-agreements --accept-source-agreements $extra | Out-Null; Refresh-Path }

& {
Say '1/4  Alati (Git, Python, Node)...'
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Write-Host 'Instaliram Git...'; WG 'Git.Git' }
if (-not (Has-Python)) { Write-Host 'Instaliram Python...'; WG 'Python.Python.3.12' '--scope=user' }
if (-not (Get-Command node -ErrorAction SilentlyContinue)) { Write-Host 'Instaliram Node...'; WG 'OpenJS.NodeJS.LTS' }
if (-not (Get-Command git -ErrorAction SilentlyContinue) -or -not (Has-Python) -or -not (Get-Command node -ErrorAction SilentlyContinue)) {
  Say 'Git, Python ili Node jos nisu dostupni. Zatvorite PowerShell, otvorite ga ponovo i nalepite istu komandu.'; return
}
New-Item -ItemType Directory -Force -Path $DIR | Out-Null
$ErrorActionPreference = 'Continue'

Say '2/4  Python alati i preuzimanje liste (par minuta)...'
$PY = Join-Path $DIR 'venv\Scripts\python.exe'
if (-not (Test-Path $PY)) { python -m venv (Join-Path $DIR 'venv') }
& $PY -m pip install -q --upgrade pip 2>$null
& $PY -m pip install -q playwright pypdf tzdata
& $PY -m playwright install chromium
& npm install -s --prefix (Join-Path $DIR 'qr') qrcode-terminal@0.12.0 2>$null | Out-Null
$R = Join-Path $DIR 'repo'
if (Test-Path (Join-Path $R '.git')) { git -C $R fetch -q origin main; git -C $R reset -q --hard origin/main }
else { git clone -q --depth 50 $REPO $R }
if (-not (Test-Path (Join-Path $R 'tools\local_update.py'))) { Say 'Preuzimanje liste nije uspelo. Uslikajte prozor i posaljite ga.'; return }
git -C $R config credential.helper manager

Say '3/4  Prva provera oglasa (do 15 minuta). Kad se otvori GitHub prijava, prijavite se nalogom cardealer-bg.'
$env:PYTHONUTF8 = '1'
& $PY (Join-Path $R 'tools\local_update.py') --force
if ($LASTEXITCODE -ne 0) {
  Say 'Prva provera nije uspela. Poslednje linije dnevnika:'
  Get-Content (Join-Path $DIR 'log.txt') -Tail 6 -ErrorAction SilentlyContinue
  Write-Host 'Uslikajte ovaj prozor i posaljite ga.'; return
}

Say '4/4  Zakazivanje (svaka 2 sata, 07-21h, i posle paljenja racunara)...'
$vbs = Join-Path $DIR 'provera.vbs'
"CreateObject(""WScript.Shell"").Run """"""$PY"""" """"$R\tools\local_update.py"""""", 0, True" | Set-Content -Path $vbs -Encoding ASCII
$min = [Math]::Abs($env:COMPUTERNAME.GetHashCode()) % 50   # svaki racunar u drugom minutu
$t1 = New-ScheduledTaskTrigger -Daily -At ((Get-Date).Date.AddHours(7).AddMinutes($min))
$t1.Repetition = (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 2) -RepetitionDuration (New-TimeSpan -Hours 14)).Repetition
$t2 = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$t2.Delay = 'PT10M'
$act = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "`"$vbs`""
$set = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 45) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName 'CAR DEALER provera oglasa' -Action $act -Trigger $t1, $t2 -Settings $set -Force | Out-Null
try { powercfg /change standby-timeout-ac 0 | Out-Null; powercfg /change hibernate-timeout-ac 0 | Out-Null } catch {}
if (Get-ScheduledTask -TaskName 'CAR DEALER provera oglasa' -ErrorAction SilentlyContinue) {
  Say 'GOTOVO. Ovaj racunar sada sam proverava oglase svaka 2 sata dok je upaljen (na struji ne ide na spavanje).'
  Write-Host "Dnevnik: $DIR\log.txt"
} else { Say 'Zakazivanje nije uspelo. Uslikajte prozor i posaljite ga.' }
}
