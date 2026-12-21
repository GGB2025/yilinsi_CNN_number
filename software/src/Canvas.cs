using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using System.Collections.Generic;
using System.Globalization;

partial class Demo:FrameworkElement {
    const string Ink="#14233C",Muted="#596C86",Faint="#75869E",Blue="#345AF1",Pale="#EBF0FF",Border="#DAE2EF",White="#FFFFFF",Green="#09866F",Dark="#11203C",Orange="#BB5B0C";
    const string UI="Microsoft YaHei UI",Num="Segoe UI",Mono="Consolas",Symbols="Segoe MDL2 Assets";
    public const int W=1440,H=874;
    DrawingContext g;
    readonly Dictionary<string,SolidColorBrush> brushes=new Dictionary<string,SolidColorBrush>();
    readonly Dictionary<string,Typeface> fonts=new Dictionary<string,Typeface>();
    class Hit {public Rect R; public Action Click; public string Name;}
    readonly List<Hit> hits=new List<Hit>();
    Point pointer=new Point(-1,-1);
    string hover="";
    Brush B(string key){
        SolidColorBrush b;
        if(!brushes.TryGetValue(key,out b)){
            b=new SolidColorBrush((Color)ColorConverter.ConvertFromString(key)); b.Freeze();brushes[key]=b;
        }
        return b;
    }
    void Box(double x,double y,double w,double h,double r,string bg,string line=null,double stroke=1){
        if(w<=0||h<=0)return;
        g.DrawRoundedRectangle(bg==null?null:B(bg),line==null?null:new Pen(B(line),stroke),new Rect(x,y,w,h),r,r);
    }
    void Dot(double x,double y,double radius,string color){g.DrawEllipse(B(color),null,new Point(x,y),radius,radius);}
    void Line(double x,double y,double x1,double y1,string color,double width=1){
        var p=new Pen(B(color),width){StartLineCap=PenLineCap.Round,EndLineCap=PenLineCap.Round};
        g.DrawLine(p,new Point(x,y),new Point(x1,y1));
    }
    void T(string text,double x,double y,double size=15,string color=Ink,bool bold=false,string face=UI,int align=0){
        string k=face+(bold?"!":"");Typeface tf;
        if(!fonts.TryGetValue(k,out tf))fonts[k]=tf=new Typeface(new FontFamily(face),FontStyles.Normal,bold?FontWeights.Bold:FontWeights.Normal,FontStretches.Normal);
        var ft=new FormattedText(text,CultureInfo.GetCultureInfo("zh-CN"),FlowDirection.LeftToRight,tf,size,B(color),VisualTreeHelper.GetDpi(this).PixelsPerDip);
        g.DrawText(ft,new Point(x-(align==1?ft.Width/2:align==2?ft.Width:0),y-ft.Height/2));
    }
    void Icon(string s,double x,double y,double size,string color){T(s,x,y,size,color,false,Symbols,1);}
    void Card(double x,double y,double w,double h){
        Box(x,y+3,w,h,18,"#080D2755");Box(x,y,w,h,18,White,"#DFE6F1");
    }
    new void Tag(string text,double x,double y,double w,string color,string bg,double h=27){
        Box(x,y-h/2,w,h,h/2,bg);T(text,x+w/2,y,13,color,true,UI,1);
    }
    void Target(string name,double x,double y,double w,double h,Action a){
        hits.Add(new Hit{R=new Rect(x,y,w,h),Name=name,Click=a});
    }
    void Btn(string name,string label,double x,double y,double w,double h,Action a,string icon="",bool primary=false,bool enabled=true){
        bool hot=hover==name&&enabled;
        string fg=!enabled?"#9BAAC0":primary?White:hot?Blue:Ink;
        Box(x,y,w,h,9,!enabled?"#F2F5FA":primary?(hot?"#2544C8":Blue):hot?Pale:White,primary||!enabled?null:hot?"#A4B8FF":Border);
        if(icon!="")Icon(icon,x+(label==""?w/2:20),y+h/2,15,fg);
        if(label!="")T(label,x+w/2+(icon==""?0:11),y+h/2,14,fg,true,UI,1);
        if(enabled)Target(name,x,y,w,h,a);
    }
    void Logo(double x,double y){
        Box(x,y,44,44,13,Blue);
        for(int j=0;j<3;j++)for(int i=0;i<3;i++)
            Box(x+9+i*9,y+9+j*9,7,7,2,(i+j==0||i+j==4)?"#7798FF":(i==j||i==1)?"#7EFBDF":White);
    }
    static readonly Color[] colors=new[]{Color.FromRgb(14,26,52),Color.FromRgb(34,55,123),Color.FromRgb(54,92,221),Color.FromRgb(31,179,245),Color.FromRgb(49,225,211),Color.FromRgb(179,255,216),Color.FromRgb(255,249,182)};
    static Color Heat(int value,int max){
        double p=Math.Max(0,Math.Min(1,(double)value/Math.Max(1,max)))*(colors.Length-1);
        int i=Math.Min(colors.Length-2,(int)p);double u=p-i;
        Color a=colors[i],b=colors[i+1];
        return Color.FromRgb((byte)(a.R+(b.R-a.R)*u),(byte)(a.G+(b.G-a.G)*u),(byte)(a.B+(b.B-a.B)*u));
    }
    BitmapSource Map(int[] values,int start,int nx,int ny,int max,bool mono=false){
        byte[] bytes=new byte[nx*ny*4];
        for(int i=0;i<nx*ny;i++){
            int v=values[i+start];var c=mono?(v!=0?Colors.White:colors[0]):Heat(v,max);
            bytes[i*4]=c.B;bytes[i*4+1]=c.G;bytes[i*4+2]=c.R;bytes[i*4+3]=255;
        }
        var res=BitmapSource.Create(nx,ny,96,96,PixelFormats.Bgra32,null,bytes,nx*4);res.Freeze();return res;
    }
    void DrawMap(int k,int c,double x,double y,double size){
        if(trace==null)return;
        g.DrawImage(maps[k][c],new Rect(x,y,size,size));
    }
    void Legend(double x,double y,int max){
        T("0",x,y,14,Muted,false,Mono);
        for(int i=0;i<96;i++){
            Color c=Heat(i,95);Box(x+17+i,y-4,1.1,8,0,c.ToString());
        }
        T(max.ToString(),x+123,y,14,Muted,false,Mono);
    }
    Hit Find(Point p){for(int i=hits.Count-1;i>=0;i--)if(hits[i].R.Contains(p))return hits[i];return null;}
    void Refresh(){InvalidateVisual();}
    protected override void OnRender(DrawingContext dc){
        base.OnRender(dc);g=dc;hits.Clear();
        Box(0,0,W,H,0,"#F1F5FB");
        Header();Pad();Features();Results();Timeline();
        if(modal!=0){
            hits.Clear();Box(0,0,W,H,0,"#88091630");Target("shade",0,0,W,H,CloseModal);
            if(modal==1)Details();else if(modal==3){if(manual)MatchDetail();else Contributions();}else Design();
        }
        g=null;
    }
    public void Snapshot(string path){
        UpdateLayout();
        var bmp=new RenderTargetBitmap(W,H,96,96,PixelFormats.Pbgra32);
        bmp.Render(this);var encoder=new PngBitmapEncoder();encoder.Frames.Add(BitmapFrame.Create(bmp));
        using(var f=File.Create(path))encoder.Save(f);
    }
}
