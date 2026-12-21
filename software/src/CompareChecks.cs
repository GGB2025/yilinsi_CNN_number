using System;
using System.Linq;
using System.IO;
using System.Windows;
using System.Text;
using System.Collections.Generic;

partial class Demo {
    static void Require(bool ok,string msg){if(!ok)throw new InvalidDataException(msg);}
    void Touch(string name){
        UpdateLayout();
        Hit item=hits.FirstOrDefault(h=>h.Name==name);
        Require(item!=null,"Missing button "+name);
        Find(new Point(item.R.X+item.R.Width/2,item.R.Y+item.R.Height/2)).Click();
        Refresh();UpdateLayout();
    }
    void CompareTests(string dir,Action<string> save){
        string[] groups={"MNIST","实拍 A","实拍 B"};
        var lines=new List<string>{"group,truth,cnn,confidence,margin,accepted,manual,similarity,second,secondScore,gap"};
        int totalC=0,totalM=0;
        using(var f=new BinaryWriter(File.Create(Path.Combine(dir,"manual_test.bin")))){
            for(int d=0;d<10;d++){
                var p=edges.Prototypes[d].Input;
                Require(edges.Run(p).First==d && edges.Run(p).Scores[d]==10000,"prototype self");
                foreach(int value in p)f.Write((byte)value);
            }
            foreach(var k in FixedEdges.Kernels)foreach(int value in k)f.Write(value);
            for(set=0;set<3;set++)for(int d=0;d<10;d++){
                Pick(d);Go(1);UpdateLayout();
                var original=trace;var oldEdge=edge;
                Touch("manual");
                Require(manual&&step==1&&LastStep==3&&Object.ReferenceEquals(edge.Input,trace.A[0]),"different input");
                for(int i=0;i<4;i++)Touch("step"+i);
                Touch("class"+d);Require(modal==3&&digit==d,"manual detail");Touch("close");
                Touch("cnn");Require(!manual&&step==8&&LastStep==8&&trace==original&&edge==oldEdge,"switch");
                if(d==trace.First)totalC++;
                if(d==edge.First)totalM++;
                lines.Add(String.Join(",",new object[]{groups[set],d,trace.First,trace.Confidence,trace.Margin,trace.Accepted,
                    edge.First,edge.Scores[edge.First],edge.Second,edge.Scores[edge.Second],edge.Margin}));
                foreach(int v in edge.Input)f.Write((byte)v);
                foreach(int v in edge.Response)f.Write(v);
                foreach(double v in edge.Means)f.Write(v);
                foreach(int v in edge.Scores)f.Write(v);
            }
        }
        set=0;
        Require(totalC==cnnHits&&totalM==edgeHits,"summary");
        File.WriteAllLines(Path.Combine(dir,"comparison.csv"),lines,new UTF8Encoding(true));
        Pick(7);Go(1);Touch("manual");save("manual");
        for(int c=0;c<8;c++){
            Touch("ch"+c);
            Require(modal==1&&channel==c,"kernel channel");
            if(c==0)save("kernel_detail");
            Touch("pixel0");Touch("pixel783");Touch("chplus");Touch("chminus");Touch("close");
        }
        Touch("step2");save("regions");Touch("ch6");Touch("roi4");save("region_detail");
        for(int i=0;i<9;i++){Touch("region"+i);Require(cell==i,"region");}
        Touch("close");Touch("step3");save("templates");Touch("class7");save("cosine");
        Touch("classNext");Touch("classPrev");Touch("close");
        Touch("design");Touch("compare");save("comparison");Touch("arch");Touch("close");
        for(int j=0;j<3;j++){
            Touch("speed");
            Require(timer.Interval.TotalMilliseconds==times[speed],"timer");
            Touch("start");Require(playing&&step==0,"manual start");Advance();
            Touch("pause");Advance();Require(!playing&&step==1,"manual pause");
            Touch("pause");Advance();Advance();Require(!playing&&step==3,"manual end");
        }
        Touch("step1");Touch("start");Advance();Mode(false);Require(!playing&&step==1,"mode during play");
        for(int i=0;i<9;i++){
            Go(i);UpdateLayout();Mode(true);UpdateLayout();Mode(false);UpdateLayout();
            Require(step==i,"CNN stage restoration");
        }
        set=1;Pick(2);Go(3);Mode(true);Go(3);save("contrast");Mode(false);
        Clear();Mode(true);UpdateLayout();Mode(false);UpdateLayout();Require(trace==null&&edge==null,"empty");
        BeginInk(new Point(PadX+77,PadY+52));AddInk(new Point(PadX+238,PadY+52));
        AddInk(new Point(PadX+124,PadY+259));EndInk();Mode(true);
        Require(trace.First==7&&Object.ReferenceEquals(edge.Input,trace.A[0]),"hand comparison");
        var hand=trace.A[0];Mode(false);Require(Object.ReferenceEquals(hand,trace.A[0]),"hand preserved");
        Undo();Require(trace==null&&edge==null,"hand undo");
        Pick(7);Go(1);
    }
}
