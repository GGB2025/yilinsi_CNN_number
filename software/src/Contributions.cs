using System;
using System.Linq;
using System.Windows;
using System.Windows.Media;

partial class Demo {
    int digit,term;
    int Product(int i){return trace.A[7][i]*model.L[3].W[digit*216+i];}
    void ExplainClass(int d){
        Stop();modal=3;digit=d;
        term=Enumerable.Range(0,216).OrderByDescending(i=>Math.Abs(Product(i))).First();Refresh();
    }
    void Contributions(){
        Dialog("全连接层   /   数字 "+digit+" 的得分","216 个特征 × 对应权重");
        Btn("classPrev","上一类别",925,130,118,36,delegate{ExplainClass((digit+9)%10); },"\uE76B");
        Btn("classNext","下一类别",1054,130,118,36,delegate{ExplainClass((digit+1)%10); },"\uE76C");
        T("216 个特征的贡献",202,255,18,Ink,true);
        int max=Math.Max(1,Enumerable.Range(0,216).Max(i=>Math.Abs(Product(i))));
        for(int i=0;i<216;i++){
            int id=i,v=Product(i);double x=202+i%18*32,y=286+i/18*32;
            double k=Math.Sqrt(Math.Abs(v)/(double)max);
            Color baseColor=v>=0?Color.FromRgb(40,83,234):Color.FromRgb(227,104,20);
            Color c=Color.FromRgb((byte)(238+(baseColor.R-238)*k),(byte)(243+(baseColor.G-243)*k),(byte)(250+(baseColor.B-250)*k));
            Box(x,y,28,28,5,c.ToString(),term==i?Ink:hover=="term"+i?Blue:null,2);
            if(term==i)Dot(x+14,y+14,3,k>.5?White:Ink);
            Target("term"+i,x,y,30,30,delegate{term=id;});
        }
        Dot(212,705,6,Blue);T("正贡献",230,705,16,Muted);
        Dot(320,705,6,"#E36814");T("负贡献",338,705,16,Muted);
        Box(810,250,428,225,14,"#F2F6FC");
        T("向量 ["+term+"]",833,286,18,Ink,true);
        T("池化 3    通道 "+(term/9+1)+"    第 "+(term%9/3+1)+" 行 · 第 "+(term%3+1)+" 列",833,325,15,Muted);
        T("特征值   ×   权重   =   贡献",833,376,15,Muted,true);
        T(trace.A[7][term]+" × ("+model.L[3].W[digit*216+term]+") = "+Product(term),833,420,24,Product(term)<0?Orange:Blue,true,Mono);
        int bias=model.L[3].B[digit],logit=trace.A[8][digit];
        T("贡献总和 + 偏置",815,523,18,Ink,true);
        T((logit-bias)+" + ("+bias+") = "+logit,815,570,22,Blue,true,Mono);
        Line(815,602,1238,602,Border);
        T("数字 "+digit+" 的最终得分",815,646,16,Muted);
        T(logit.ToString(),1235,644,32,Ink,true,Mono,2);
    }
}
