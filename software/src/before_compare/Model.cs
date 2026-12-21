using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Collections.Generic;

sealed class Layer {
    public int CI,CO;
    public int[] W,B,M,S;
    public Layer(BinaryReader r,int ci,int co,bool fc) {
        CI=ci; CO=co;
        W=r.ReadBytes(ci*co*(fc?1:9)).Select(b=>(int)unchecked((sbyte)b)).ToArray();
        B=Read(r,co);
        if(!fc){M=Read(r,co); S=Read(r,co);}
    }
    static int[] Read(BinaryReader r,int count) {
        var a=new int[count]; for(int i=0;i<count;i++) a[i]=r.ReadInt32(); return a;
    }
}
sealed class Trace {
    public int[][] A=new int[9][];
    public int[][] Acc=new int[3][];
    public int First,Second,Margin,Confidence;
    public bool Accepted {get{return Margin>=8565;}}
    public IEnumerable<int[]> All() {
        for(int j=0;j<3;j++){yield return Acc[j];yield return A[j*2+1];yield return A[j*2+2];}
        yield return A[7];yield return A[8];
    }
}
sealed class Model {
    public static readonly int[] Size={28,28,14,14,7,7,3,1,1};
    public static readonly int[] Channels={1,12,12,24,24,24,24,216,10};
    public Layer[] L;
    public int[][] Examples=new int[30][];
    public Model() {
        using(var r=new BinaryReader(Assembly.GetExecutingAssembly().GetManifestResourceStream("model"))) {
            L=new[]{new Layer(r,1,12,false),new Layer(r,12,24,false),new Layer(r,24,24,false),new Layer(r,216,10,true)};
            for(int i=0;i<30;i++) Examples[i]=r.ReadBytes(784).Select(b=>(int)b).ToArray();
            if(Examples[29].Length!=784||r.BaseStream.Position!=r.BaseStream.Length)throw new InvalidDataException();
        }
    }
    // Exact display mapping from nn_confidence.vh.
    public static int Score(int margin) {
        if(margin<=0)return 0;
        if(margin>=34000)return 99;
        if(margin<8565)return (margin*7)>>10;
        int d=margin-8565;
        return Math.Min(99,60+((d+(d>>1)+(d>>4)+(d>>6))>>10));
    }
    public Trace Run(int[] image) {
        var t=new Trace(); t.A[0]=image;
        for(int j=0;j<3;j++) {
            Layer z=L[j]; int n=Size[2*j],m=n/2,area=n*n;
            int[] src=t.A[j*2], acc=t.Acc[j]=new int[area*z.CO];
            int[] a=t.A[j*2+1]=new int[acc.Length], p=t.A[j*2+2]=new int[m*m*z.CO];
            for(int co=0;co<z.CO;co++){
                int start=co*area;
                for(int i=0;i<area;i++)acc[start+i]=z.B[co];
                for(int ci=0;ci<z.CI;ci++)for(int ky=-1;ky<=1;ky++)for(int kx=-1;kx<=1;kx++){
                    int w=z.W[(co*z.CI+ci)*9+4+ky*3+kx];
                    if(w==0)continue;
                    for(int y=Math.Max(0,-ky);y<n-Math.Max(0,ky);y++){
                        int si=ci*area+(y+ky)*n+kx,di=start+y*n;
                        for(int x=Math.Max(0,-kx);x<n-Math.Max(0,kx);x++)acc[di+x]+=w*src[si+x];
                    }
                }
                for(int i=start;i<start+area;i++)a[i]=Math.Max(0,Math.Min(255,(acc[i]*z.M[co])>>z.S[co]));
                for(int y=0;y<m;y++)for(int x=0;x<m;x++){
                    int k=start+2*y*n+2*x;
                    p[co*m*m+y*m+x]=Math.Max(Math.Max(a[k],a[k+1]),Math.Max(a[k+n],a[k+n+1]));
                }
            }
        }
        t.A[7]=t.A[6];t.A[8]=new int[10];
        for(int d=0;d<10;d++){
            int score=L[3].B[d];
            for(int i=0;i<216;i++)score+=L[3].W[d*216+i]*t.A[7][i];
            t.A[8][d]=score;
        }
        var indices=Enumerable.Range(0,10).OrderByDescending(k=>t.A[8][k]).ToArray();
        t.First=indices[0];t.Second=indices[1];t.Margin=t.A[8][t.First]-t.A[8][t.Second];
        t.Confidence=Score(t.Margin); return t;
    }
    // Direct ink already has a binary mask. Use V2's half-open OR bins.
    public static int[] Fit(bool[] ink,int n) {
        int left=n,top=n,right=-1,bottom=-1;
        for(int y=0;y<n;y++)for(int x=0;x<n;x++)if(ink[y*n+x]){
            left=Math.Min(left,x);right=Math.Max(right,x);top=Math.Min(top,y);bottom=Math.Max(bottom,y);
        }
        int w=right-left+1,h=bottom-top+1,m=Math.Max(w,h);
        if(m<=0)return null;
        int dw=(w*20+m-1)/m,dh=(h*20+m-1)/m;
        int[] a=new int[784];
        for(int y=0;y<dh;y++)for(int x=0;x<dw;x++){
            int sx=x*w/dw,sy=y*h/dh,ex=Math.Max(sx+1,(x+1)*w/dw),ey=Math.Max(sy+1,(y+1)*h/dh);
            for(int i=sy;i<ey;i++)for(int j=sx;j<ex;j++)
                if(ink[(i+top)*n+left+j])a[(y+(28-dh)/2)*28+x+(28-dw)/2]=255;
        }
        return a;
    }
    public string Test(string golden) {
        int words=0;
        using(var r=new BinaryReader(File.OpenRead(golden))){
            for(int j=10;j<30;j++){
                Trace t=Run(Examples[j]);
                foreach(var a in t.All())foreach(int v in a){
                    if(v!=r.ReadInt32())throw new InvalidDataException("Golden "+j+" word "+words);
                    words++;
                }
                if(t.First!=r.ReadInt32()||t.Margin!=r.ReadInt32())throw new InvalidDataException("class / margin");
            }
            if(words!=690920||r.BaseStream.Position!=r.BaseStream.Length)throw new InvalidDataException();
        }
        for(int i=0;i<10;i++)if(Run(Examples[i]).First!=i)throw new Exception("example");
        if(Score(0)!=0||Score(8564)!=58||Score(8565)!=60||Score(34000)!=99)throw new Exception("score");
        return "PASS 20/20 Golden, "+words+" int32 values, classes & margins; 10/10 MNIST demo cases; confidence boundaries";
    }
}
