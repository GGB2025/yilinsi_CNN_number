param([switch]$Test,[switch]$Stage)
$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
$fw=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319'
$wpf=Join-Path $fw 'WPF'
$exe=Join-Path (Split-Path $PSScriptRoot -Parent) 'CNN_Number.exe'
if($Stage){
    $dir=New-Item -ItemType Directory -Path 'staged' -Force
    $exe=Join-Path $dir.FullName 'CNN_Number.exe'
}
$flags=@('/nologo','/target:winexe','/codepage:65001','/optimize+','/platform:anycpu','/resource:model.bin,model',"/out:$exe")
foreach ($dll in @('WindowsBase','PresentationCore','PresentationFramework')){$flags+="/reference:$wpf/$dll.dll"}
$flags+="/reference:$fw/System.Xaml.dll"
if(Test-Path 'app.ico'){$flags+='/win32icon:app.ico'}
& "$fw/csc.exe" @flags *.cs
if($LASTEXITCODE -ne 0){throw 'C# build failed'}
if($Test){
    $proc=Start-Process -FilePath $exe -ArgumentList ('--test "' + $PSScriptRoot + '"') -WindowStyle Hidden -Wait -PassThru
    Get-Content -LiteralPath test.log -Encoding UTF8
    if($proc.ExitCode -ne 0){throw 'Self test failed'}
}
