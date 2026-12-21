param([switch]$Record)
$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Reflection;
using System.Collections.Generic;
public static class DumpCNN {
    public static bool Equal(byte[] a,byte[] b){return System.Linq.Enumerable.SequenceEqual(a,b);}
    public static byte[] Run(string path) {
        Type type=Assembly.Load(File.ReadAllBytes(path)).GetType("Model");
        object m=Activator.CreateInstance(type);
        var examples=(int[][])type.GetField("Examples").GetValue(m);
        if(examples.Length!=30)throw new Exception("missing samples");
        var stream=new MemoryStream();
        using(var writer=new BinaryWriter(stream)){
            foreach(int[] image in examples) {
                object t=type.GetMethod("Run").Invoke(m,new object[]{image});
                Type tt=t.GetType();
                foreach(var a in (IEnumerable<int[]>)tt.GetMethod("All").Invoke(t,null))
                    foreach(int v in a)writer.Write(v);
                foreach(int x in image)writer.Write(x);
                foreach(string key in new[]{"First","Second","Margin","Confidence"})
                    writer.Write((int)tt.GetField(key).GetValue(t));
                writer.Write((bool)tt.GetProperty("Accepted").GetValue(t));
            }
        }
        return stream.ToArray();
    }
}
'@
$refPath=Join-Path $PSScriptRoot 'before_compare/trace30.bin'
if($Record){
    if(Test-Path $refPath){throw 'Reference already stored'}
    $old=(Resolve-Path 'before_compare/CNN_Number.exe').Path
    [IO.File]::WriteAllBytes($refPath,[DumpCNN]::Run($old))
    Get-FileHash -LiteralPath $refPath | Format-List
    exit 0
}
$referenceBytes=[IO.File]::ReadAllBytes($refPath)
$newBytes=[DumpCNN]::Run((Resolve-Path '../CNN_Number.exe').Path)
if($newBytes.Length -ne 30*((34546+784+4)*4+1) -or ![DumpCNN]::Equal($referenceBytes,$newBytes)){throw 'CNN mismatch'}
foreach($file in 'Model.cs','model.bin'){
    if((Get-FileHash -LiteralPath $file).Hash -ne (Get-FileHash -LiteralPath "before_compare/$file").Hash){throw "Modified $file"}
}
"PASS old/new 30 samples: 1,036,380 int32 values + inputs, Top2, margin, confidence and acceptance; Model.cs and model.bin unchanged"
