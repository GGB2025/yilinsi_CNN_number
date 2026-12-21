using System;
using System.Linq;
using System.Windows;
using System.Windows.Media;

partial class Demo {
    void Timeline(){
        Card(32,668,1376,182);
        T(manual?"人工核流程":"网络数据流",56,698,19,Ink,true);
        T((step+1)+" / "+(LastStep+1),184,699,16,manual?Green:Blue,true,Mono);
        Btn("prev","",897,682,38,34,delegate{Go(step-1); },"\uE76B",false,step>0);
        Btn("next","",943,682,38,34,delegate{Go(step+1); },"\uE76C",false,step<LastStep);
        Btn("speed",new[]{"0.5×","1×","2×"}[speed],990,682,62,34,Faster);
        Btn("pause",playing?"暂停":step==LastStep?"重播":"继续",1062,682,112,34,PauseOrPlay,playing?"\uE769":"\uE768",false,trace!=null);
        Btn("start","从头演示",1186,682,198,34,Start,"\uE768",true,trace!=null);
        if(manual){ManualSteps();return;}
        for(int i=0;i<9;i++){
            int k=i;double x=56+i*150;bool sel=step==i;
            Box(x,730,128,99,11,sel?"#EAF0FF":hover=="step"+i?"#F1F6FF":"#F6F8FC",sel?Blue:"#E3EAF3",sel?2:1);
            if(sel)Box(x+47,730,34,4,2,Blue);
            if(trace!=null&&i<7){
                int ch=0,n=Model.Size[i],size=n*n,best=-1;
                for(int c=0;c<Model.Channels[i];c++){
                    int score=0;for(int j=0;j<size;j++)score+=trace.A[i][c*size+j];
                    if(score>best){best=score;ch=c;}
                }
                if(i!=0){Box(x+52,741,33,33,4,"#B8CBFE");Box(x+49,744,33,33,4,"#6786E4");}
                double left=x+(i==0?47:45);
                Box(left,747,34,34,4,"#0E1A34");DrawMap(i,ch,left+2,749,30);
            }else if(trace!=null&&i==7){
                Box(x+39,746,50,34,5,"#0E1A34");g.DrawImage(maps[7][0],new Rect(x+42,748,44,30));
            }else if(trace!=null&&i==8){
                double lo=trace.A[8].Min(),hi=trace.A[8].Max();
                for(int j=0;j<10;j++){
                    double h=4+28*(trace.A[8][j]-lo)/Math.Max(1,hi-lo);
                    Box(x+39+j*5,779-h,3.7,h,1.6,j==trace.First?Blue:"#91A7D1");
                }
            }else Icon("\uE80A",x+64,761,23,"#9CADC7");
            T(shortNames[i],x+64,794,15,sel?Blue:Ink,true,UI,1);
            T(dims[i].Replace(" ",""),x+64,815,13,sel?Blue:Muted,false,Mono,1);
            if(i<8)Icon("\uE76C",x+139,779,12,step>i?Blue:"#99A9BE");
            Target("step"+i,x,730,128,99,delegate{Go(k);});
        }
    }
    void Flatten(){
        Box(432,169,612,414,12,"#F4F7FC");
        int hot=-1;if(hover.StartsWith("vec"))int.TryParse(hover.Substring(3),out hot);
        for(int i=0;i<216;i++){
            double x=452+i%18*32,y=190+i/18*30+(i/18/3)*5;
            int v=trace.A[7][i];
            Box(x,y,30,28,4,Heat(v,maxes[7]).ToString(),hot==i?Blue:null,2);
            T(v.ToString(),x+15,y+14,14,v>maxes[7]*.47?Ink:White,true,Mono,1);
            Target("vec"+i,x,y,30,28,delegate{});
        }
        if(hot>=0)T("向量 ["+hot+"]  =  通道 "+(hot/9+1)+"   第 "+(hot%9/3+1)+" 行   第 "+(hot%3+1)+" 列  =  "+trace.A[7][hot],432,612,16,Blue,true);
        else {T("激活值",633,614,15,Muted);Legend(695,614,maxes[7]);}
    }
    void FinalLayer(){
        int a=trace.First,b=trace.Second;int[] scores=trace.A[8];
        for(int j=0;j<2;j++){
            int d=j==0?a:b;double x=432+j*313;
            Box(x,169,299,140,12,j==0?Pale:"#E6F7F3");
            T(j==0?"最高分":"次高分",x+20,198,16,Muted,true);
            T(d.ToString(),x+39,256,52,j==0?Blue:Green,true,Num,1);
            T(scores[d].ToString(),x+276,257,30,Ink,true,Mono,2);
        }
        T("分差与拒识",432,354,17,Ink,true);
        T(scores[a]+"   −   ("+scores[b]+")   =   "+trace.Margin,432,393,24,Blue,true,Mono);
        T(trace.Margin+(trace.Accepted?" ≥ 8565     接收":" < 8565     拒识"),432,433,17,trace.Accepted?Green:Orange,true);
        Line(432,466,1044,466,Border);
        T("置信度映射",432,498,17,Ink,true);
        T("0 → 0%            8565 → 60%            ≥ 34000 → 99%",432,536,17,Muted,true);
        T(trace.Margin+"   →   "+trace.Confidence+"%",432,588,24,Blue,true,Mono);
    }
}
