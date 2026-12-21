# In-memory WPF test against the built EXE. No input is sent to other windows.
$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
$asm=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Resolve-Path '../CNN_Number.exe').Path))
$type=$asm.GetType('Demo')
$flags=[Reflection.BindingFlags]'Instance,NonPublic'
$win=[Windows.Window]::new()
$demo=$type.GetConstructors()[0].Invoke([object[]]@($win.psobject.BaseObject))
$win.Content=$demo
$handle=([Windows.Interop.WindowInteropHelper]::new($win)).EnsureHandle()
$source=[Windows.Interop.HwndSource]::FromHwnd($handle)
function Read-Field([string]$name){$type.GetField($name,$flags).GetValue($demo)}
function Invoke-DemoKey([Windows.Input.Key]$key){
    $e=[Windows.Input.KeyEventArgs]::new([Windows.Input.Keyboard]::PrimaryDevice,$source,0,$key)
    $e.RoutedEvent=[Windows.Input.Keyboard]::PreviewKeyDownEvent
    $win.RaiseEvent($e)
    if(!$e.Handled){throw "unhandled key $key"}
}
try{
    Invoke-DemoKey D2
    $original=Read-Field trace
    if($original.First -ne 2){throw 'D2'}
    Invoke-DemoKey Tab
    if(!(Read-Field manual)){throw 'Tab'}
    Invoke-DemoKey Enter
    if(!(Read-Field playing)){throw 'Enter'}
    Invoke-DemoKey Space
    if(Read-Field playing){throw 'Space'}
    foreach($i in 1..5){Invoke-DemoKey Right}
    if((Read-Field step) -ne 3){throw 'manual final index'}
    Invoke-DemoKey Tab
    if((Read-Field manual) -or (Read-Field step) -ne 8 -or (Read-Field trace) -ne $original){throw 'return'}
    Invoke-DemoKey Left
    if((Read-Field step) -ne 7){throw 'Left'}
    Invoke-DemoKey F11
    if(!(Read-Field full)){throw 'F11'}
    Invoke-DemoKey Escape
    if(Read-Field full){throw 'Escape'}
    Invoke-DemoKey Delete
    if($null -ne (Read-Field trace)){throw 'Delete'}
    Invoke-DemoKey Tab
    Invoke-DemoKey NumPad5
    if((Read-Field sample) -ne 5){throw 'NumPad5'}
    Invoke-DemoKey C
    if($null -ne (Read-Field edge)){throw 'C'}
    'PASS WPF routed keys: Tab, F11/Escape, Enter, Space, Left/Right, D2, NumPad5, C/Delete'
} finally {$win.Close()}
