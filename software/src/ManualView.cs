using System;
using System.Linq;
using System.Windows;
using System.Windows.Media;

partial class Demo {
    static string MeanText(double value){return value.ToString("0.0",System.Globalization.CultureInfo.InvariantCulture);}
    void EdgeMaps(){
        int peak=step==1?1020:Math.Max(1,(int)Math.Ceiling(edge.Means.Max()));
        for(int c=0;c<8;c++){
            int id=c;double x=432+(c%4)*155,y=169+(c/4)*212;
            bool hot=hover=="ch"+c;
            Box(x,y,147,201,12,"#F0F5FA",hot?Green:Border,hot?2:1);
            T(FixedEdges.Names[c],x+73.5,y+23,17,hot?Green:Ink,true,UI,1);
            if(step==1){
                Box(x+7,y+45,133,147,9,"#0E1A34");
                g.DrawImage(responses[c],new Rect(x+10.5,y+55,126,126));
            }else{
                for(int a=0;a<9;a++){
                    double v=edge.Means[c*9+a],xx=x+8+a%3*44,yy=y+50+a/3*46;
                    Box(xx,yy,42,44,5,Heat((int)Math.Round(v),peak).ToString());
                    T(MeanText(v),xx+21,yy+22,13,v>peak*.47?Ink:White,true,Mono,1);
                }
            }
            Target("ch"+c,x,y,147,201,delegate{OpenDetail(id);});
        }
        T(step==1?"边缘响应":"区域均值",608,614,15,Muted);Legend(690,614,peak);
    }
    void Matches(){
        for(int i=0;i<10;i++){
            int id=i;bool top=i==edge.First,second=i==edge.Second;
            double x=432+(i%5)*124,y=169+(i/5)*183;
            Box(x,y,115,172,12,top?"#E0F7F0":second?Pale:"#F4F7FB",hover=="class"+i||top?Green:second?Blue:Border,top?2:1);
            T(i.ToString(),x+57.5,y+19,18,Ink,true,Num,1);
            Box(x+11,y+36,93,93,8,"#0E1A34");
            g.DrawImage(prototypes[i],new Rect(x+15.5,y+40.5,84,84));
            T(edge.Scores[i].ToString(),x+57.5,y+149,21,top?Green:second?Blue:Muted,true,Mono,1);
            Target("class"+i,x,y,115,172,delegate{ScoreDetails(id);});
        }
        Box(432,540,612,84,12,"#F1F6FB");
        T("第一名  "+edge.First,452,563,16,Green,true);T("第二名  "+edge.Second,642,563,16,Blue,true);
        T("分差",873,563,16,Muted,true);
        T(edge.Scores[edge.First].ToString(),452,598,23,Ink,true,Mono);
        T(edge.Scores[edge.Second].ToString(),642,598,23,Ink,true,Mono);
        T(edge.Margin.ToString(),873,598,23,Ink,true,Mono);
    }
    void ManualSteps(){
        string[] titles={"输入","人工 3 × 3 卷积","九宫格均值","原型匹配"};
        string[] shape={"28 × 28","8 核 + ReLU","8 × 3 × 3  →  72","10 个原型"};
        for(int i=0;i<4;i++){
            int k=i;double x=56+i*341;bool sel=step==i;
            Box(x,730,305,99,12,sel?"#E0F7F0":hover=="step"+i?"#EDF8F6":"#F6F8FC",sel?Green:Border,sel?2:1);
            if(trace==null)Icon("\uE80A",x+52,779,27,Muted);
            else if(i==2){
                for(int p=0;p<9;p++)Box(x+22+(p%3)*21,749+(p/3)*21,19,19,3,Heat((int)edge.Means[p],Math.Max(1,(int)Math.Ceiling(edge.Means.Max()))).ToString());
            }else{
                Box(x+20,747,65,65,8,"#0E1A34");
                g.DrawImage(i==0?maps[0][0]:i==1?responses[0]:prototypes[edge.First],new Rect(x+24,751,57,57));
            }
            T(titles[i],x+110,765,18,sel?Green:Ink,true);
            T(shape[i],x+110,795,15,Muted);
            if(i<3)Icon("\uE76C",x+323,779,14,step>i?Green:"#99A9BE");
            Target("step"+i,x,730,305,99,delegate{Go(k);});
        }
    }
    void ManualKernel(int x,int y,int value){
        int[] patch=new int[9],weights=FixedEdges.Kernels[channel];int sum=0;
        for(int i=0;i<9;i++){
            patch[i]=FixedEdges.Pixel(edge.Input,x+i%3-1,y+i/3-1);
            sum+=patch[i]*weights[i];
        }
        T("输入像素",670,275,17,Ink,true);T("固定核",870,275,17,Ink,true);
        Matrix(patch,3,670,310);Matrix(weights,3,870,310);
        T("×",840,380,27,Muted,true,Num,1);T("=",1044,380,25,Muted,true,Num,1);
        T("乘积之和",1144,348,16,Muted,false,UI,1);
        T(sum.ToString(),1144,392,28,Green,true,Mono,1);
        Box(670,494,568,190,14,"#EFF8F6");
        T("逐项相乘再求和",694,525,16,Ink,true);
        T(String.Join(" + ",patch.Select((p,i)=>(p*weights[i])<0?"("+(p*weights[i])+")":(p*weights[i]).ToString())),694,565,16,Green,true,Mono);
        T("ReLU",694,610,17,Ink,true);
        T("max(0, "+sum+") = "+value,694,649,23,Green,true,Mono);
    }
    void GridDetail(){
        int row=cell/3,col=cell%3;
        int[] b=FixedEdges.Bounds;
        int w=b[col+1]-b[col],h=b[row+1]-b[row],sum=0;
        for(int i=0;i<9;i++){
            int id=i;double v=edge.Means[channel*9+i];
            double x=670+i%3*114,y=278+i/3*82;
            Box(x,y,107,75,10,cell==i?Green:hover=="region"+i?"#DCF5EE":"#F0F5FB");
            T(MeanText(v),x+53,y+37,22,cell==i?White:Ink,true,Mono,1);
            Target("region"+i,x,y,107,75,delegate{cell=id;});
        }
        for(int y=b[row];y<b[row+1];y++)for(int x=b[col];x<b[col+1];x++)sum+=edge.Response[channel*784+y*28+x];
        T("九宫格均值",670,251,18,Ink,true);
        T("第 "+(row+1)+" 行  ·  第 "+(col+1)+" 列",202,711,16,Muted);
        T(w+" × "+h+" 像素",594,711,16,Green,true,UI,2);
        Box(670,557,568,144,12,"#EFF8F6");
        T("响应总和 ÷ 像素数",694,596,17,Ink,true);
        T(sum+" / "+(w*h)+" = "+MeanText(edge.Means[channel*9+cell]),694,654,25,Green,true,Mono);
    }
    void MatchDetail(){
        Dialog("原型匹配   /   数字 "+digit,"72 维向量   ·   余弦相似度 × 10,000");
        Btn("classPrev","上一类别",925,130,118,36,delegate{ScoreDetails((digit+9)%10); },"\uE76B");
        Btn("classNext","下一类别",1054,130,118,36,delegate{ScoreDetails((digit+1)%10); },"\uE76C");
        double[] a=edge.Means,b=edges.Prototypes[digit].Means;
        int peak=Math.Max(1,(int)Math.Ceiling(Math.Max(a.Max(),b.Max())));
        for(int j=0;j<2;j++){
            double y=250+j*190;
            T(j==0?"当前输入":"固定原型",202,y,17,Ink,true);
            g.DrawImage(j==0?maps[0][0]:prototypes[digit],new Rect(202,y+23,126,126));
            for(int c=0;c<8;c++){
                double x=358+c*111;
                T(FixedEdges.Names[c],x+45,y+14,15,Muted,false,UI,1);
                for(int i=0;i<9;i++){
                    double v=(j==0?a:b)[c*9+i];
                    Box(x+i%3*31,y+45+i/3*31,29,29,4,Heat((int)Math.Round(v),peak).ToString());
                }
            }
        }
        Box(202,623,1036,109,14,"#EFF8F6");
        T("向量点积",227,651,15,Muted,true);
        T(MeanText(FixedEdges.Dot(a,b)),227,695,22,Ink,true,Mono);
        T("模长乘积",491,651,15,Muted,true);
        T(MeanText(Math.Sqrt(FixedEdges.Dot(a,a)*FixedEdges.Dot(b,b))),491,695,22,Ink,true,Mono);
        T("相似度分",953,651,15,Muted,true);
        T(edge.Scores[digit]+" / 10000",953,695,24,Green,true,Mono);
        T("÷",424,695,24,Muted,true);T("× 10000 ≈",743,695,21,Muted,true);
    }
}
