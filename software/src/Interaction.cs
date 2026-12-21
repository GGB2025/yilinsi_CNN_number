using System;
using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using System.Collections.Generic;
using System.Linq;

partial class Demo {
    readonly Model model=new Model();
    Trace trace;
    readonly FixedEdges edges=new FixedEdges();
    FixedTrace edge;
    bool manual;
    int savedCnnStep=1,entryStep=1;
    int cnnHits,edgeHits;
    int LastStep {get{return manual?3:8;}}
    readonly string[] manualNames={"输入图像","人工卷积 + ReLU","九宫格均值","原型匹配"};
    readonly string[] manualDims={"1 × 28 × 28","8 × 28 × 28","8 × 3 × 3","72 → 10"};
    readonly BitmapSource[] responses=new BitmapSource[8],prototypes=new BitmapSource[10];
    void PrepareComparison(){
        for(int d=0;d<10;d++)prototypes[d]=Map(edges.Prototypes[d].Input,0,28,28,255,true);
        for(int i=0;i<30;i++){
            int truth=i<10?i:(i-10)/2;
            if(model.Run(model.Examples[i]).First==truth)cnnHits++;
            if(edges.Run(model.Examples[i]).First==truth)edgeHits++;
        }
    }
    void Mode(bool useManual){
        if(manual==useManual||drawing)return;
        Stop();CloseModal();
        if(delay.IsEnabled)Recognize();
        if(useManual){
            savedCnnStep=step;
            entryStep=step==0?0:step==8?3:step>=6?2:1;
            step=entryStep;
        }else step=step==entryStep?savedCnnStep:new[]{0,1,6,8}[step];
        manual=useManual;Refresh();
    }
    void Advance(){
        if(!playing)return;
        if(step<LastStep)step++;
        if(step==LastStep)Stop();
        Refresh();
    }
    BitmapSource[][] maps=new BitmapSource[8][];
    int[] maxes=new int[9];
    int step=1, sample=7, set=0, pen=1, speed=1;
    bool playing, drawing, full;
    Window window;
    WindowState previous;
    int modal, channel, cell, inputChannel;
    const int PadX=56,PadY=169,N=308;
    class Stroke {public int D; public readonly List<Point> Points=new List<Point>();}
    List<Stroke> strokes=new List<Stroke>();
    readonly DispatcherTimer timer=new DispatcherTimer();
    readonly DispatcherTimer delay=new DispatcherTimer();
    readonly int[] diameters={8,14,21};
    readonly int[] times={5000,2600,1300};
    public Demo(Window host){
        Width=W;Height=H;Focusable=true;window=host;
        RenderOptions.SetBitmapScalingMode(this,BitmapScalingMode.NearestNeighbor);
        PrepareComparison();
        timer.Tick+=delegate{Advance();};
        delay.Interval=TimeSpan.FromMilliseconds(320);
        delay.Tick+=delegate{delay.Stop();Recognize();};
        if(host!=null)host.PreviewKeyDown+=KeyPressed;
        Pick(7);
    }
    void Stop(){playing=false;timer.Stop();}
    void Start(){
        if(trace==null)return;
        if(playing)Stop();
        else {step=0;playing=true;timer.Interval=TimeSpan.FromMilliseconds(times[speed]);timer.Start();}
        Refresh();
    }
    void PauseOrPlay(){
        if(trace==null)return;
        if(playing)Stop();
        else{if(step==LastStep)step=0;playing=true;timer.Interval=TimeSpan.FromMilliseconds(times[speed]);timer.Start();}
        Refresh();
    }
    void Go(int index){Stop();step=Math.Max(0,Math.Min(index,LastStep));Refresh();}
    void Faster(){speed=(speed+1)%3;timer.Interval=TimeSpan.FromMilliseconds(times[speed]);Refresh();}
    void Fullscreen(){
        if(window==null)return;
        if(!full){
            previous=window.WindowState;window.WindowState=WindowState.Normal;window.WindowStyle=WindowStyle.None;
            window.ResizeMode=ResizeMode.NoResize;window.WindowState=WindowState.Maximized;
        }else{
            window.WindowState=WindowState.Normal;window.WindowStyle=WindowStyle.SingleBorderWindow;
            window.ResizeMode=ResizeMode.CanResize;window.WindowState=previous;
        }
        full=!full;Refresh();
    }
    void KeyPressed(object sender,KeyEventArgs e){
        if(e.Key==Key.Escape){if(modal!=0)CloseModal();else if(full)Fullscreen();else Stop();Refresh();}
        else if(e.Key==Key.F11)Fullscreen();
        else if(drawing)return;
        else if(e.Key==Key.Tab){if(!e.IsRepeat)Mode(!manual);}
        else if(modal!=0){
            if(modal==1&&(e.Key==Key.Left||e.Key==Key.Right))ChangeChannel(e.Key==Key.Left?-1:1);
            if(modal==3&&(e.Key==Key.Left||e.Key==Key.Right))ScoreDetails((digit+(e.Key==Key.Left?9:1))%10);
        }else if(e.Key==Key.Space&&!e.IsRepeat)PauseOrPlay();
        else if(e.Key==Key.Left||e.Key==Key.Right)Go(step+(e.Key==Key.Left?-1:1));
        else if(e.Key==Key.Delete||e.Key==Key.C)Clear();
        else if(e.Key==Key.Z&&Keyboard.Modifiers==ModifierKeys.Control)Undo();
        else if(e.Key==Key.Enter){if(delay.IsEnabled)Recognize();if(trace!=null){Stop();Start();}}
        else if(e.Key>=Key.D0&&e.Key<=Key.D9)Pick((int)e.Key-(int)Key.D0);
        else if(e.Key>=Key.NumPad0&&e.Key<=Key.NumPad9)Pick((int)e.Key-(int)Key.NumPad0);
        else return;
        e.Handled=true;
    }
    void Pick(int digit){
        delay.Stop();Stop();strokes.Clear();sample=digit;
        Predict(model.Examples[set==0?digit:10+2*digit+set-1]);
    }
    void Clear(){
        delay.Stop();Stop();sample=-1;trace=null;edge=null;strokes.Clear();Refresh();
    }
    void Undo(){
        if(strokes.Count==0)return;
        strokes.RemoveAt(strokes.Count-1);Stop();Recognize();
    }
    static void Stamp(bool[] mask,Point p,double r){
        int x0=Math.Max(0,(int)Math.Floor(p.X-r)),x1=Math.Min(N-1,(int)Math.Ceiling(p.X+r));
        int y0=Math.Max(0,(int)Math.Floor(p.Y-r)),y1=Math.Min(N-1,(int)Math.Ceiling(p.Y+r));
        for(int y=y0;y<=y1;y++)for(int x=x0;x<=x1;x++){
            double dx=x+.5-p.X,dy=y+.5-p.Y;
            if(dx*dx+dy*dy<=r*r)mask[y*N+x]=true;
        }
    }
    void Recognize(){
        delay.Stop();
        if(strokes.Count==0){Clear();return;}
        bool[] mask=new bool[N*N];
        foreach(Stroke s in strokes){
            Point prev=s.Points[0];
            foreach(Point p in s.Points){
                Vector v=p-prev;int d=Math.Max(1,(int)Math.Ceiling(v.Length));
                for(int j=1;j<=d;j++)Stamp(mask,prev+v*((double)j/d),s.D/2.0);
                prev=p;
            }
        }
        if(strokes.All(s=>s.Points.All(p=>(p-s.Points[0]).Length<4))){Clear();return;}
        var img=Model.Fit(mask,N);if(img!=null)Predict(img);
        else Clear();
    }
    void Predict(int[] img){
        trace=model.Run(img);
        edge=edges.Run(img);
        for(int c=0;c<8;c++)responses[c]=Map(edge.Response,c*784,28,28,1020);
        for(int k=0;k<8;k++){
            maxes[k]=trace.A[k].Max();
            int n=Model.Size[k]; maps[k]=new BitmapSource[k==7?1:Model.Channels[k]];
            if(k==7)maps[k][0]=Map(trace.A[k],0,18,12,maxes[k]);
            else for(int c=0;c<maps[k].Length;c++)maps[k][c]=Map(trace.A[k],c*n*n,n,n,maxes[k],k==0);
        }
        Refresh();
    }
    Point Local(Point p){return new Point(Math.Max(0,Math.Min(N-1,p.X-PadX)),Math.Max(0,Math.Min(N-1,p.Y-PadY)));}
    void BeginInk(Point p){
        Stop();delay.Stop();trace=null;edge=null;sample=-1;drawing=true;
        var stroke=new Stroke{D=diameters[pen]};stroke.Points.Add(Local(p));strokes.Add(stroke);Refresh();
    }
    void AddInk(Point p){
        var path=strokes.Last().Points;
        if((path.Last()-Local(p)).Length>.5){path.Add(Local(p));Refresh();}
    }
    void EndInk(){
        if(!drawing)return;drawing=false;
        if(IsMouseCaptured)ReleaseMouseCapture();
        delay.Start();Refresh();
    }
    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e){
        base.OnMouseLeftButtonDown(e);Focus();Point p=e.GetPosition(this);
        if(modal==0&&new Rect(PadX,PadY,N,N).Contains(p)){
            BeginInk(p);CaptureMouse();e.Handled=true;return;
        }
        var hit=Find(p);if(hit!=null){hit.Click();e.Handled=true;Refresh();}
    }
    protected override void OnMouseMove(MouseEventArgs e){
        base.OnMouseMove(e);pointer=e.GetPosition(this);
        if(drawing){if(e.LeftButton==MouseButtonState.Pressed)AddInk(pointer);else EndInk();return;}
        var hit=Find(pointer);
        bool inside=modal==0&&new Rect(PadX,PadY,N,N).Contains(pointer);
        Cursor=inside?Cursors.Pen:hit==null||hit.Name=="modal"||hit.Name=="shade"?Cursors.Arrow:Cursors.Hand;
        string h=hit==null?"":hit.Name;
        if(h!=hover){hover=h;Refresh();}
    }
    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e){
        base.OnMouseLeftButtonUp(e);if(drawing){AddInk(e.GetPosition(this));EndInk();}
    }
    protected override void OnLostMouseCapture(MouseEventArgs e){base.OnLostMouseCapture(e);EndInk();}
    protected override void OnMouseLeave(MouseEventArgs e){base.OnMouseLeave(e);hover="";Refresh();}
    void CloseModal(){modal=0;hover="";Refresh();}
    void OpenDesign(){Stop();modal=2;Refresh();}
    void ScoreDetails(int d){
        if(!manual){ExplainClass(d);return;}
        Stop();modal=3;digit=d;Refresh();
    }
    void OpenDetail(int c){
        Stop();modal=1;channel=c;inputChannel=0;
        if(manual){
            cell=0;
            for(int i=1;i<(step==1?784:9);i++){
                if(step==1?edge.Response[c*784+i]>edge.Response[c*784+cell]:edge.Means[c*9+i]>edge.Means[c*9+cell])cell=i;
            }
            Refresh();return;
        }
        int n=Model.Size[step];
        cell=0;for(int i=1;i<n*n;i++)if(trace.A[step][c*n*n+i]>trace.A[step][c*n*n+cell])cell=i;
        Refresh();
    }
    void ChangeChannel(int delta){int count=manual?8:Model.Channels[step];OpenDetail((channel+delta+count)%count);}
}
