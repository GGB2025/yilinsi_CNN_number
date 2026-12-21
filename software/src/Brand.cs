using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Collections.Generic;

partial class Demo {
    public void Brand(string folder){
        int[] sizes={16,32,48,64,128,256};
        var frames=new List<byte[]>();
        foreach(int n in sizes){
            var v=new DrawingVisual();
            using(var ctx=v.RenderOpen()){
                g=ctx;
                g.PushTransform(new ScaleTransform(n/44.0,n/44.0));Logo(0,0);g.Pop();g=null;
            }
            var bmp=new RenderTargetBitmap(n,n,96,96,PixelFormats.Pbgra32);bmp.Render(v);
            var encoder=new PngBitmapEncoder();encoder.Frames.Add(BitmapFrame.Create(bmp));
            using(var stream=new MemoryStream()){encoder.Save(stream);frames.Add(stream.ToArray());}
        }
        using(var w=new BinaryWriter(File.Create(Path.Combine(folder,"app.ico")))){
            w.Write((short)0);w.Write((short)1);w.Write((short)sizes.Length);
            int off=6+16*sizes.Length;
            for(int i=0;i<sizes.Length;i++){
                w.Write((byte)sizes[i]);w.Write((byte)sizes[i]);w.Write((short)0);w.Write((short)1);w.Write((short)32);
                w.Write(frames[i].Length);w.Write(off);off+=frames[i].Length;
            }
            foreach(var frame in frames)w.Write(frame);
        }
    }
}
