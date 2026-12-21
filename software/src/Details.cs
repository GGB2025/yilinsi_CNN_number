using System;
using System.Linq;
using System.Windows;
using System.Windows.Media;

partial class Demo {
    void Dialog(string title,string subtitle){
        Card(164,102,1112,670);Target("modal",164,102,1112,670,delegate{});
        T(title,202,148,24,Ink,true);
        T(subtitle,202,190,16,Muted);
        Btn("close","",1196,129,42,38,CloseModal,"\uE711");
        Line(202,219,1238,219,Border);
    }
    void Matrix(int[] a,int n,double x,double y,int best=-1){
        int s=n==3?48:62;
        for(int i=0;i<a.Length;i++){
            double xx=x+i%n*s,yy=y+i/n*s;
            Box(xx,yy,s-4,s-4,7,i==best?Blue:"#EDF2FA");
            T(a[i].ToString(),xx+(s-4)/2,yy+(s-4)/2,18,i==best?White:a[i]<0?"#AC465E":Ink,true,Mono,1);
        }
    }
    void Details(){
        int n=manual?28:Model.Size[step],count=manual?8:Model.Channels[step],j=(step-1)/2;
        int x=cell%n,y=cell/n,idx=channel*n*n+cell,v=manual?edge.Response[idx]:trace.A[step][idx];
        bool conv=step%2==1;
        Dialog((manual?FixedEdges.Names[channel]:names[step])+"   /   通道 "+(channel+1)+" / "+count,manual?
            (step==1?"人工固定核   ·   3 × 3   ·   补零 1":"区域均值   ·   9 + 10 + 9 像素"):conv?
            "3 × 3 卷积   ·   步长 1   ·   补零 1":"2 × 2 最大池化   ·   步长 2");
        Btn("chminus","上一通道",925,130,118,36,delegate{ChangeChannel(-1); },"\uE76B");
        Btn("chplus","下一通道",1054,130,118,36,delegate{ChangeChannel(1); },"\uE76C");
        T("输出特征图",202,251,18,Ink,true);T(n+" × "+n,594,251,16,Muted,false,Mono,2);
        const int side=392; double pitch=(double)side/n;
        if(manual)g.DrawImage(responses[channel],new Rect(202,278,side,side));
        else DrawMap(step,channel,202,278,side);
        Line(630,245,630,728,Border);
        if(manual&&step==2){
            int[] b=FixedEdges.Bounds;
            for(int i=0;i<9;i++){
                int id=i,c=i%3,r=i/3;
                double xx=202+b[c]*pitch,yy=278+b[r]*pitch;
                double w=(b[c+1]-b[c])*pitch,h=(b[r+1]-b[r])*pitch;
                Box(xx,yy,w,h,0,null,"#A8B8D9",1);
                Target("roi"+i,xx,yy,w,h,delegate{cell=id;});
            }
            int col=cell%3,row=cell/3;
            Box(202+b[col]*pitch,278+b[row]*pitch,(b[col+1]-b[col])*pitch,(b[row+1]-b[row])*pitch,0,null,"#FFBB43",3);
            GridDetail();return;
        }
        for(int i=1;i<n;i++){
            Line(202+i*pitch,278,202+i*pitch,670,"#376C84A4");
            Line(202,278+i*pitch,594,278+i*pitch,"#376C84A4");
        }
        Box(202+x*pitch,278+y*pitch,pitch,pitch,0,null,"#FFBB43",2.5);
        for(int i=0;i<n*n;i++){
            int id=i;Target("pixel"+i,202+i%n*pitch,278+i/n*pitch,pitch,pitch,delegate{cell=id;});
        }
        T("第 "+(y+1)+" 行  ·  第 "+(x+1)+" 列",202,711,16,Muted);
        T("激活值  "+v,594,711,17,Blue,true,UI,2);
        if(manual){ManualKernel(x,y,v);return;}
        if(conv){
            Layer l=model.L[j];int[] pixels=new int[9],weights=new int[9];int subtotal=0;
            for(int i=0;i<9;i++){
                int u=x+i%3-1,w=y+i/3-1;
                pixels[i]=(u<0||w<0||u>=n||w>=n)?0:trace.A[step-1][(inputChannel*n+w)*n+u];
                weights[i]=l.W[(channel*l.CI+inputChannel)*9+i];
                subtotal+=pixels[i]*weights[i];
            }
            T("输入通道  "+(inputChannel+1)+" / "+l.CI,670,254,17,Ink,true);
            if(l.CI>1){
                Btn("inputPrev","",862,237,33,32,delegate{inputChannel=(inputChannel+l.CI-1)%l.CI;},"\uE76B");
                Btn("inputNext","",903,237,33,32,delegate{inputChannel=(inputChannel+1)%l.CI;},"\uE76C");
            }
            T("卷积核权重",870,306,15,Muted,true);T("输入像素",670,306,15,Muted,true);
            Matrix(pixels,3,670,333);Matrix(weights,3,870,333);
            T("×",840,400,26,Muted,true,Num,1);T("=",1044,400,25,Muted,true,Num,1);
            T("乘积之和",1144,363,15,Muted,false,UI,1);
            T(subtotal.ToString(),1144,404,27,Blue,true,Mono,1);
            int acc=trace.Acc[j][idx],bias=l.B[channel],m=l.M[channel],shift=l.S[channel];
            Box(670,503,568,208,14,"#F2F6FC");
            T("通道求和 + 偏置",692,536,16,Ink,true);
            T((acc-bias)+" + ("+bias+") = "+acc,692,574,20,Blue,true,Mono);
            T("定点缩放与限幅",692,621,16,Ink,true);
            T("clip(("+acc+" × "+m+") >> "+shift+") = "+v,692,663,19,Blue,true,Mono);
        }else{
            int p=Model.Size[step-1],z=channel*p*p+2*y*p+2*x;
            int[] src=trace.A[step-1],patch={src[z],src[z+1],src[z+p],src[z+p+1]};
            T("输入窗口",670,264,18,Ink,true);
            Matrix(patch,2,676,316,Array.IndexOf(patch,v));
            Icon("\uE72A",869,377,31,Muted);
            Box(929,316,246,120,14,Pale);T("最大值",1052,348,16,Muted,true,UI,1);T(v.ToString(),1052,395,32,Blue,true,Mono,1);
            T("输入  "+p+" × "+p+"       →       输出  "+n+" × "+n,670,535,20,Blue,true);
            if(p==7)T("向下取整，舍弃末行和末列",670,590,16,Muted);
        }
    }
    void Design(){
        Dialog("网络设计","Ti60F225  ·  INT8 权重  ·  INT32 累加");
        Btn("arch","CNN 结构",820,130,141,36,delegate{modal=2;},"",modal==2);
        Btn("compare","CNN vs 人工固定卷积核",970,130,207,36,delegate{modal=4;},"",modal==4);
        if(modal==4){
            string[,] comparison={
                {"卷积核来源","从训练数据学习","固定的 8 个方向核"},
                {"卷积层数","3 层，逐层组合笔画","1 层，提取局部边缘"},
                {"位置特征","3 次池化，保留 216 维","九宫格均值，共 72 维"},
                {"分类依据","全连接层学习类别得分","与 10 个固定原型比较余弦相似度"},
                {"歪斜、断笔","训练增强可提高适应性","边缘位置和方向改变时更易失配"},
                {"内置样本 Top1",cnnHits+" / 30",edgeHits+" / 30"}};
            T("比较项",224,260,17,Muted,true);T("CNN",456,260,20,Blue,true);T("人工固定卷积核",838,260,18,Green,true);
            for(int i=0;i<6;i++){
                double y=325+65*i;
                if(i%2==0)Box(202,y-29,1036,58,9,"#F2F6FC");
                T(comparison[i,0],224,y,17,Ink,true);
                T(comparison[i,1],456,y,17,i==5?Blue:Ink,i==5);
                T(comparison[i,2],838,y,17,i==5?Green:Ink,i==5);
            }
            T("按最高分统计，含拒识候选。30 个内置示例只用于演示。",222,720,15,Muted);
            return;
        }
        string[] cols={"处理阶段","输出尺寸","关键操作"};
        double[] pos={220,478,705};
        for(int j=0;j<3;j++)T(cols[j],pos[j],252,15,Muted,true);
        string[,] rows={
            {"手写输入","1 × 28 × 28","等比缩放，居中二值化笔迹"},
            {"卷积 1 ＋ 池化","12 × 14 × 14","3 × 3 卷积、ReLU、2 × 2 最大池化"},
            {"卷积 2 ＋ 池化","24 × 7 × 7","合并笔画特征，扩展到 24 通道"},
            {"卷积 3 ＋ 池化","24 × 3 × 3","保留 3 × 3 空间位置"},
            {"展平 ＋ 全连接","216 → 10","按通道、行、列展开并计算得分"},
            {"取最大值 ＋ 拒识","0 – 9","前两名分差低于 8565 时拒识"}};
        for(int i=0;i<6;i++){
            double y=295+i*49;
            if(i%2==0)Box(202,y-23,1036,46,8,"#F2F6FC");
            for(int j=0;j<3;j++)T(rows[i,j],pos[j],y,j==1?18:16,j==1?Blue:Ink,j!=2,j==1?Mono:UI);
        }
        Line(202,578,1238,578,Border);
        T("训练与部署",202,610,18,Ink,true);
        T("预训练    55,000 张 MNIST  ·  28 轮",202,650,16,Muted);
        T("量化微调    混入 135 张实拍图  ·  16 轮",705,650,16,Muted);
        T("INT8 权重    10,044 字节",202,686,16,Muted);
        T("离线测试    MNIST  9,849 / 10,000       实拍  60 / 60       实拍通过拒识阈值  58 / 60",202,724,16,Blue,true);
    }
}
