param(
 [string]$EfinityHome='C:/Efinity/2025.1',
 [string]$PythonPath='python', [string]$BuildFolder='', [string]$WorkFolder='',
 [switch]$CheckOnly, [switch]$ImplementationOnly, [int]$Seed=5, [int]$MaxThreads=8
)
$ErrorActionPreference='Stop'
$taskRoot=Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $taskRoot
# Resolve the user's test Python before adding the SDK to PATH. Tool children
# receive the SDK Python home only while launched, never the Conda home.
$PythonPath=(Get-Command $PythonPath -ErrorAction Stop).Source
foreach($taskEnv in @(Get-ChildItem Env:)){
 if($taskEnv.Name -match '^(PYTHON|CONDA|VIRTUAL_ENV|_CE_CONDA|_CE_M)' -or $taskEnv.Name -in @('QT_PLUGIN_PATH','QT_QPA_PLATFORM_PLUGIN_PATH')){
  Remove-Item -LiteralPath ('Env:'+ $taskEnv.Name)
 }
}
$env:PYTHONUTF8='1'
$env:PYTHONNOUSERSITE='1'
& $PythonPath tools/nn_verify_project.py
if($LASTEXITCODE -ne 0){throw 'NN source / ROM / regression integrity gate failed'}
& $PythonPath tools/nn_static_check.py *> analysis/nn_v2_rtl/build_static.log
if($LASTEXITCODE -ne 0){throw 'Full active-project public-interface elaboration failed'}
if($CheckOnly){Write-Output 'PASS NN V2 build prerequisites; synthesis/bitstream not run';exit 0}
foreach($exe in @('efx_map.exe','efx_pnr.exe','efx_run.bat')){
 if(!(Test-Path -LiteralPath (Join-Path $EfinityHome ('bin/'+$exe)))){throw ('Missing Efinity 2025.1 tool: '+$exe+'; set -EfinityHome')}
}
if(!$BuildFolder){$BuildFolder='outflow_nn_v2_'+(Get-Date -Format 'yyyyMMdd_HHmmss')}
if(!$WorkFolder){$WorkFolder='work_'+$BuildFolder}
foreach($taskFolder in @($BuildFolder,$WorkFolder)){
 $taskResolved=[System.IO.Path]::GetFullPath((Join-Path $taskRoot $taskFolder))
 if(!$taskResolved.StartsWith($taskRoot+[System.IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)){throw 'Build/work path must remain within project'}
 if(Test-Path -LiteralPath $taskResolved){throw 'Use fresh build/work directories'}
 New-Item -ItemType Directory -Path $taskResolved | Out-Null
}
$env:EFINITY_HOME=$EfinityHome
$env:EFXPT_HOME=Join-Path $EfinityHome 'pt'
$env:EFXPGM_HOME=Join-Path $EfinityHome 'pgm'
$env:EFINITY_BINPATH=Join-Path $EfinityHome 'bin'
$env:EFXDBG_HOME=Join-Path $EfinityHome 'debugger'
$env:EFXIPM_HOME=Join-Path $EfinityHome 'ipm'
$env:EFXSVF_HOME=Join-Path $EfinityHome 'debugger/svf_player'
$env:EFXSERDESDBG_HOME=Join-Path $EfinityHome 'debugger/serdes_debug_tool'
$env:EFINITY_USER_DIR_INI=Join-Path $env:LOCALAPPDATA 'efinity/user_dir.ini'
$env:PATH=(Join-Path $EfinityHome 'bin')+';'+(Join-Path $EfinityHome 'python311/bin')+';'+$env:PATH
$env:QT_PLUGIN_PATH=Join-Path $EfinityHome 'bin'
$env:QT_QPA_PLATFORM_PLUGIN_PATH=Join-Path $EfinityHome 'python311/platforms'
$env:QT_LOGGING_CONF=Join-Path $EfinityHome 'bin/lc.ini'
Copy-Item -LiteralPath (Join-Path $taskRoot 'ti60f225_oob.xml') -Destination (Join-Path $BuildFolder 'project_used.xml')
Copy-Item -LiteralPath (Join-Path $taskRoot 'doc/NN_V2_MANIFEST.json') -Destination (Join-Path $BuildFolder 'nn_manifest_used.json')
function Invoke-NNStage([string]$Stage,[string]$Executable,[string[]]$Arguments){
 @{stage=$Stage;started=(Get-Date -Format o)} | ConvertTo-Json | Set-Content (Join-Path $BuildFolder 'nn_build_status.json') -Encoding UTF8
 $env:PYTHONHOME=Join-Path $EfinityHome 'python311'
 try{
  $native=Start-Process $Executable -WindowStyle Hidden -ArgumentList ($Arguments | ForEach-Object {'"'+$_.Replace('"','\"')+'"'}) -RedirectStandardOutput (Join-Path $BuildFolder ($Stage+'_console.log')) -RedirectStandardError (Join-Path $BuildFolder ($Stage+'_console.err')) -PassThru
 }finally{Remove-Item Env:PYTHONHOME -ErrorAction SilentlyContinue}
 $nativeHandle=$native.Handle
 $native.WaitForExit()
 if($native.ExitCode -ne 0){throw ($Stage+' failed; inspect console logs')}
}
$mapArgs=@('--project','ti60f225_oob','--family','Titanium','--device','Ti60F225','--output-dir',$BuildFolder,
 '--project-xml',(Join-Path $taskRoot 'ti60f225_oob.xml'),'--binary-db',(Join-Path $BuildFolder 'ti60f225_oob.vdb'),'--root=ti60f225_oob_top',
 '--veri_options=verilog_mode=sv_09,vhdl_mode=vhdl_2008',('--work-dir='+$WorkFolder),('--write-efx-verilog='+$BuildFolder+'/ti60f225_oob.map.v'),
 '--I=rtl','--I=rtl/nn','--I=rtl/nn/weights','--I=rtl/ocr','--I=rtl/edge','--I=ip/csi_rx_controller')
Invoke-NNStage 'map' (Join-Path $EfinityHome 'bin/efx_map.exe') $mapArgs
& $PythonPath tools/nn_ram_inference_gate.py $BuildFolder *> (Join-Path $BuildFolder 'ram_inference_gate.log')
if($LASTEXITCODE -ne 0){throw 'NN BRAM inference gate rejected EFX-0657; stopped before P&R'}
& $PythonPath tools/nn_map_resource_gate.py $BuildFolder *> (Join-Path $BuildFolder 'map_resource_gate.log')
if($LASTEXITCODE -ne 0){throw 'Mapped resource demand exceeds device capacity; stopped before interface generation / P&R'}
Invoke-NNStage 'interface' (Join-Path $EfinityHome 'python311/bin/python.exe') @((Join-Path $EfinityHome 'scripts/efx_run.py'),'ti60f225_oob','--prj','-f','interface','--output_dir',$BuildFolder,'--work_dir',$WorkFolder)
$pnrArgs=@('--circuit','ti60f225_oob','--family','Titanium','--device','Ti60F225','--operating_conditions','I3',
 '--vdb_file',(Join-Path $BuildFolder 'ti60f225_oob.vdb'),'--use_vdb_file','on','--output_dir',$BuildFolder,'--work_dir',$WorkFolder,
 '--log_file',(Join-Path $BuildFolder 'ti60f225_oob.log'),'--place_file',(Join-Path $BuildFolder 'ti60f225_oob.place'),'--route_file',(Join-Path $BuildFolder 'ti60f225_oob.route'),
 '--sync_file',(Join-Path $BuildFolder 'ti60f225_oob.interface.csv'),'--sdc_file','constr/j7_menu.sdc','--seed',[string]$Seed,
 '--optimization_level','TIMING_3','--placer_effort_level','2','--max_threads',[string]$MaxThreads,'--beneficial_skew','on','--print_critical_path','10','--generate_prevpr_netlist','on')
Invoke-NNStage 'pnr' (Join-Path $EfinityHome 'bin/efx_pnr.exe') $pnrArgs
& $PythonPath tools/nn_resource_gate.py $BuildFolder *> (Join-Path $BuildFolder 'resource_gate.log')
if($LASTEXITCODE -ne 0){throw 'Resource gate rejected; .bit/.hex packaging was not run'}
& $PythonPath tools/nn_strict_timing_gate.py $BuildFolder *> (Join-Path $BuildFolder 'timing_gate.log')
if($LASTEXITCODE -ne 0){throw 'Timing gate rejected; .bit/.hex packaging was not run'}
if($ImplementationOnly){
 @{stage='implementation_complete';hardware_verified=$false;source_manifest='doc/NN_V2_MANIFEST.json';build_directory=$BuildFolder;bitstream_generated=$false} | ConvertTo-Json | Set-Content (Join-Path $BuildFolder 'nn_build_status.json') -Encoding UTF8
 Write-Output ('Synthesis and place/route completed in '+$BuildFolder+'; bitstream generation not requested')
 exit 0
}
Invoke-NNStage 'pgm' (Join-Path $EfinityHome 'python311/bin/python.exe') @((Join-Path $EfinityHome 'scripts/efx_run.py'),'ti60f225_oob','--prj','-f','pgm','--output_dir',$BuildFolder,'--work_dir',$WorkFolder)
& $PythonPath tools/nn_post_build_verify.py $BuildFolder *> (Join-Path $BuildFolder 'post_build_verification.log')
if($LASTEXITCODE -ne 0){throw 'Post-build source / project metadata integrity gate failed'}
@{stage='complete';hardware_verified=$false;source_manifest='doc/NN_V2_MANIFEST.json';build_directory=$BuildFolder} | ConvertTo-Json | Set-Content (Join-Path $BuildFolder 'nn_build_status.json') -Encoding UTF8
Write-Output ('Built in '+$BuildFolder+'; board programming/validation has not been performed')
