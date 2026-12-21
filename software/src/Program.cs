using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Controls;
using System.Windows.Threading;
using System.Windows.Interop;

partial class Demo {
    // Run production inference and the presentation surface without a visible window.
    public void TestRun(string folder) {
        Brand(folder);
        string status=model.Test(Path.Combine(folder,"golden.bin"));
        Measure(new Size(W,H));Arrange(new Rect(0,0,W,H));UpdateLayout();
        Action<string> save=delegate(string name){Refresh();UpdateLayout();Snapshot(Path.Combine(folder,name+".png"));};
        save("home");OpenDetail(1);save("detail");CloseModal();OpenDesign();save("design");CloseModal();
        Pick(2);Go(5);save("conv3");Go(6);OpenDetail(1);save("pool");CloseModal();
        Go(7);save("flatten");Go(8);save("output");ExplainClass(trace.First);save("fc");CloseModal();Clear();Go(1);save("empty");
        BeginInk(new Point(PadX+77,PadY+52));AddInk(new Point(PadX+238,PadY+52));
        AddInk(new Point(PadX+124,PadY+259));EndInk();Recognize();
        if(trace.First!=7)throw new Exception("handwrite: "+trace.First);
        status+="\nPASS drawn seven, margin "+trace.Margin+", score "+trace.Confidence;
        save("hand");Undo();if(trace!=null)throw new Exception("undo");
        for(int i=0;i<30;i++){
            set=i<10?0:(i-10)%2+1;Pick(i<10?i:(i-10)/2);
            if(!trace.Accepted)save("reject");
            for(digit=0;digit<10;digit++)if(Enumerable.Range(0,216).Sum(k=>Product(k))+model.L[3].B[digit]!=trace.A[8][digit])throw new Exception("FC");
        }
        Clear();if(trace!=null)throw new Exception("clear");
        set=0; Pick(7);Go(1);UpdateLayout();
        Find(new Point(600,240)).Click();if(modal!=1||channel!=1)throw new Exception("channel target");CloseModal();UpdateLayout();
        Find(new Point(1240,389+7*21)).Click();if(modal!=3||digit!=7)throw new Exception("class target");CloseModal();UpdateLayout();
        Find(new Point(56+4*150+60,760)).Click();if(step!=4)throw new Exception("layer target");
        Start();if(!playing||step!=0)throw new Exception("start");PauseOrPlay();if(playing)throw new Exception("pause");
        status+="\nPASS 300 FC contribution sums, feature/channel/score navigation, start/pause";
        CompareTests(folder,save);
        status+="\nPASS dual predictions, 30 shared inputs, manual kernels, 9 regions, 10 prototypes, switches, three speeds, hand input and both timelines. Top1: CNN "+cnnHits+"/30, fixed "+edgeHits+"/30";
        File.WriteAllText(Path.Combine(folder,"test.log"),status+"\nPASS clear, undo, 30 sample selections and rendering");
    }
}
static class Program {
    [STAThread] static int Main(string[] args){
        // Normal startup needs no external model or working directory.
        bool test=args.Length==2&&args[0]=="--test";
        try{
            var app=new Application();
            if(test){new Demo(null).TestRun(args[1]);return 0;}
            var window=new Window{Title="手写数字识别  ·  CNN",Background=new SolidColorBrush(Color.FromRgb(241,245,251)),
              WindowStartupLocation=WindowStartupLocation.CenterScreen,Width=Math.Min(1460,SystemParameters.WorkArea.Width*.96),
              Height=Math.Min(920,SystemParameters.WorkArea.Height*.96),MinWidth=760,MinHeight=500,WindowState=WindowState.Maximized};
            var demo=new Demo(window);
            window.Content=new Viewbox{Stretch=Stretch.Uniform,Child=demo};
            window.ContentRendered+=delegate{demo.Focus();};
            return app.Run(window);
        }catch(Exception ex){
            if(test)File.WriteAllText(Path.Combine(args[1],"test.log"),ex.ToString());
            else MessageBox.Show(ex.Message,"手写数字识别");
            return 1;
        }
    }
}
