using System;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

partial class Demo {
    readonly string[] names={"输入图像","卷积层 1","最大池化 1","卷积层 2","最大池化 2","卷积层 3","最大池化 3","展平","全连接层"};
    readonly string[] shortNames={"输入","卷积 1","池化 1","卷积 2","池化 2","卷积 3","池化 3","展平","全连接"};
    readonly string[] dims={"1 × 28 × 28","12 × 28 × 28","12 × 14 × 14","24 × 14 × 14","24 × 7 × 7","24 × 7 × 7","24 × 3 × 3","216","10"};
    void Header(){
        Box(0,0,W,82,0,White);Line(0,82,W,82,Border);
        Logo(32,19);T("手写数字识别",90,40,25,Ink,true);
        Box(563,15,314,52,14,"#EFF3FA",Border);
        for(int i=0;i<2;i++){
            bool m=i==1,selected=manual==m;double x=m?716:568;
            string key=m?"manual":"cnn";
            Box(x,20,m?156:146,42,11,selected?(m?Green:Blue):hover==key?White:"#EFF3FA");
            T(m?"人工卷积核":"CNN",x+(m?78:73),41,m?17:19,selected?White:Muted,true,m?UI:Num,1);
            Target(key,x,18,m?156:146,46,delegate{Mode(m);});
        }
        Btn("design","网络设计",1120,22,131,38,OpenDesign,"\uE8A9");
        Btn("full",full?"退出全屏":"全屏演示",1264,22,144,38,Fullscreen,full?"\uE73F":"\uE740");
    }
    void Pad(){
        Card(32,104,356,544);
        T("手写输入",56,136,21,Ink,true);
        Box(PadX,PadY,N,N,13,"#101D37");
        g.PushClip(new RectangleGeometry(new Rect(PadX,PadY,N,N),13,13));
        for(int i=1;i<22;i++)for(int j=1;j<22;j++)Dot(PadX+i*14,PadY+j*14,1.05,"#30415B");
        for(int j=0;j<2;j++)for(int i=0;i<2;i++){
            double x=PadX+17+i*(N-34),y=PadY+17+j*(N-34);
            Line(x,y,x+(i==0?13:-13),y,"#506486",1.7);Line(x,y,x,y+(j==0?13:-13),"#506486",1.7);
        }
        if(sample>=0&&trace!=null){
            for(int i=0;i<784;i++)if(trace.A[0][i]!=0)
                Box(PadX+14+i%28*10,PadY+14+i/28*10,10.2,10.2,.5,White);
        }else if(strokes.Count==0){
            Icon("\uE70F",210,299,38,"#8EABDB");T("写一个数字",210,353,20,"#D4E1FC",true,UI,1);
        }else foreach(var s in strokes){
            var path=new StreamGeometry();
            using(var ctx=path.Open()){
                ctx.BeginFigure(s.Points[0],false,false);
                ctx.PolyLineTo(s.Points,true,true);
            }
            var ink=new Pen(B(White),s.D){StartLineCap=PenLineCap.Round,EndLineCap=PenLineCap.Round,LineJoin=PenLineJoin.Round};
            g.PushTransform(new TranslateTransform(PadX,PadY));
            Dot(s.Points[0].X,s.Points[0].Y,s.D/2.0,White);g.DrawGeometry(null,ink,path);g.Pop();
        }
        g.Pop();
        Box(56,493,112,38,9,"#F1F5FA");
        for(int i=0;i<3;i++){
            int id=i;double x=59+36*i;
            if(i==pen||hover=="pen"+i)Box(x,496,34,32,7,i==pen?White:Pale,i==pen?Border:null);
            Dot(x+17,512,3+i*2,i==pen?Blue:Muted);Target("pen"+i,x,494,35,36,delegate{pen=id;});
        }
        Btn("undo","撤销",179,493,86,38,Undo,"\uE7A7",false,strokes.Count>0);
        Btn("clear","清空",276,493,88,38,Clear,"\uE74D",false,sample>=0||strokes.Count>0);
        Line(56,548,364,548,Border);
        T("载入示例",56,572,15,Ink,true);
        string kind=new[]{"MNIST","实拍 A","实拍 B"}[set];
        T(kind,338,572,14,Blue,true,UI,2);Icon("\uE895",356,572,14,Blue);
        Target("set",255,552,111,37,delegate{set=(set+1)%3;Pick(sample>=0?sample:7);});
        for(int i=0;i<10;i++){
            int id=i;double x=56+31.2*i;
            Box(x,596,27,32,7,sample==i?Blue:hover=="sample"+i?Pale:"#F0F4FA");
            T(i.ToString(),x+13.5,611,17,sample==i?White:Ink,true,Num,1);
            Target("sample"+i,x,591,30,42,delegate{Pick(id);});
        }
    }
    void Features(){
        Card(408,104,660,544);
        T(manual?manualNames[step]:names[step]+(step<7&&step%2==1?" + ReLU":""),432,136,21,Ink,true);
        Tag(manual?manualDims[step]:dims[step],899,136,145,Blue,Pale,30);
        if(trace==null){
            Box(432,169,612,455,12,"#F5F8FC");
            Icon("\uE80A",738,373,36,"#98ACC8");
            T("等待输入",738,426,19,Muted,true,UI,1);return;
        }
        if(step==0){
            Box(432,169,612,414,13,"#0E1A34");DrawMap(0,0,542,180,392);
            for(int i=0;i<=28;i++){
                Line(542+i*14,180,542+i*14,572,"#375C7293");Line(542,180+i*14,934,180+i*14,"#375C7293");
            }
            Box(598,236,280,280,0,null,"#59DCC3",1.5);
            T("黑  0     白  255",432,614,15,Muted);
            Box(885,607,14,14,2,null,Green,1.5);T("有效区  20 × 20",1044,614,15,Muted,false,UI,2);return;
        }
        if(manual){if(step==3)Matches();else EdgeMaps();return;}
        if(step==7){Flatten();return;}
        if(step==8){FinalLayer();return;}
        int count=Model.Channels[step],cols=count==12?4:6,rows=count/cols;
        double gap=8,tw=(612-gap*(cols-1))/cols,th=(414-gap*(rows-1))/rows;
        for(int i=0;i<count;i++){
            int id=i;double x=432+i%cols*(tw+gap),y=169+i/cols*(th+gap),side=Math.Min(tw,th)-6;
            bool hot=hover=="ch"+i;
            Box(x,y,tw,th,10,"#0E1A34");
            DrawMap(step,i,x+(tw-side)/2,y+(th-side)/2,side);
            Box(x+4,y+4,23,18,4,"#CC0E1A34");T((i+1).ToString("00"),x+15.5,y+13,12,"#B3C8F1",true,Mono,1);
            if(hot){Box(x,y,tw,th,10,null,Blue,3);Icon("\uE8A3",x+tw-15,y+15,13,White);}
            Target("ch"+i,x,y,tw,th,delegate{OpenDetail(id);});
        }
        T("激活值",633,614,15,Muted);Legend(695,614,maxes[step]);
    }
    void Results(){
        Card(1088,104,320,544);T("识别结果",1112,136,21,Ink,true);
        bool has=trace!=null,ok=has&&(manual||trace.Accepted);
        int first=has?(manual?edge.First:trace.First):-1,second=has?(manual?edge.Second:trace.Second):-1;
        int[] scores=has?(manual?edge.Scores:trace.A[8]):null;
        string accent=manual?Green:Blue;
        if(has)Tag(manual?"原型匹配":ok?"已接收":"低置信度",1298,136,86,ok?Green:Orange,ok?"#E3F7F0":"#FFF1DE");
        else Tag("待输入",1298,136,86,Muted,"#EFF3F8");
        T(!has?"–":first.ToString(),1167,199,79,has?(ok?accent:Orange):"#A9B9D0",true,Num,1);
        T(has&&!ok?"候选 · 拒识":"预测数字",1167,251,14,Muted,false,UI,1);
        double cx=1313,cy=199,r=36;
        g.DrawEllipse(null,new Pen(B("#EAF0F7"),7),new Point(cx,cy),r,r);
        double ratio=!has?0:manual?scores[first]/10000.0:trace.Confidence/100.0;
        if(ratio>0){
            double a=Math.Min(.99999,ratio)*Math.PI*2;
            var ring=new StreamGeometry();using(var ctx=ring.Open()){
                ctx.BeginFigure(new Point(cx,cy-r),false,false);
                ctx.ArcTo(new Point(cx+r*Math.Sin(a),cy-r*Math.Cos(a)),new Size(r,r),0,a>Math.PI,SweepDirection.Clockwise,true,false);
            }
            g.DrawGeometry(null,new Pen(B(ok?"#10B497":"#E08D21"),7){StartLineCap=PenLineCap.Round,EndLineCap=PenLineCap.Round},ring);
        }
        T(!has?"–":manual?scores[first].ToString():trace.Confidence+"%",cx,cy-1,manual?20:24,Ink,true,Num,1);
        T(manual?"相似度分":"置信度",cx,251,14,Muted,false,UI,1);
        Box(1104,268,288,77,10,"#F3F6FB");
        T("当前输入",1116,282,13,Muted);T("内置命中",1380,282,13,Muted,false,UI,2);
        for(int i=0;i<2;i++){
            bool m=i==1;int pred=has?(m?edge.First:trace.First):-1;
            double y=305+i*25;string color=m?Green:Blue;
            T(m?"人工核":"CNN",1116,y,15,color,true);
            T(has?pred.ToString():"–",1185,y,17,Ink,true,Num,1);
            bool wrong=has&&sample>=0&&pred!=sample;
            bool rejected=has&&!m&&!trace.Accepted;
            string note=!has?"":m?(sample<0?edge.Scores[pred]+" 分":wrong?"误判":"命中"):
                trace.Confidence+"%"+(rejected?"  拒识":wrong?"  误判":"");
            T(note,1205,y,14,wrong||rejected?Orange:Muted);
            T((m?edgeHits:cnnHits)+" / 30",1380,y,15,color,true,Mono,2);
        }
        T(manual?"余弦相似度分":"分类得分",1112,366,16,Ink,true);
        double min=has&&!manual?Math.Min(0,scores.Min()):0,max=manual?10000:has?Math.Max(0,scores.Max()):1;
        double scale=164/Math.Max(1,max-min),zero=1139-min*scale;
        for(int d=0;d<10;d++){
            double y=389+d*21;bool top=d==first,runner=d==second;
            int v=has?scores[d]:0;
            if(has){int id=d;Target("class"+d,1105,y-10,286,21,delegate{ScoreDetails(id);});}
            if(top||hover=="class"+d)Box(1105,y-10,286,20,6,manual?"#E4F7F2":Pale,hover=="class"+d?"#A6BFFF":null);
            T(d.ToString(),1120,y,15,top?accent:Muted,true,Num,1);
            Box(1139,y-4,164,8,4,"#EFF3F9");
            string bar=top?accent:runner?(manual?Blue:Green):manual?"#ACD8D2":v<0?"#B9C7DB":"#84A4F5";
            if(has){
                Box(zero+Math.Min(0,v)*scale,y-4,Math.Abs(v)*scale,8,3,bar);
                if(!manual)Line(zero,y-6,zero,y+6,"#8A99B2");
            }
            T(has?v.ToString():"–",1384,y,15,top||runner?bar:Muted,top||runner,Mono,2);
        }
        Box(1112,598,272,33,8,"#F3F6FB");
        T("分差  "+(has?(manual?edge.Margin:trace.Margin).ToString():"–"),1124,614,14,Ink,true);
        T(manual?"满分  10000":"门槛  8565",1373,614,14,Muted,false,UI,2);
    }
}
