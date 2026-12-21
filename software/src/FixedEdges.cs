using System;
using System.Linq;

// Intentionally independent of Model.Examples, training data and all CNN parameters.
sealed class FixedTrace {
    public readonly int[] Input,Response=new int[8*784],Scores=new int[10];
    public readonly double[] Means=new double[72];
    public int First,Second;
    public int Margin {get{return Scores[First]-Scores[Second];}}
    public FixedTrace(int[] image){Input=image;}
}

sealed class FixedEdges {
    public static readonly string[] Names={"上边界","下边界","左边界","右边界","左上斜边","右下斜边","右上斜边","左下斜边"};
    public static readonly int[] Bounds={0,9,19,28};
    public static readonly int[][] Kernels=MakeKernels();
    static int[][] MakeKernels(){
        int[][] positive={
            new[]{-1,-2,-1, 0,0,0, 1,2,1},
            new[]{-1,0,1, -2,0,2, -1,0,1},
            new[]{-2,-1,0, -1,0,1, 0,1,2},
            new[]{0,-1,-2, 1,0,-1, 2,1,0}
        };
        return positive.SelectMany(a=>new[]{a,a.Select(x=>-x).ToArray()}).ToArray();
    }
    // Fixed upright monoline glyphs. Coordinates in a 16 x 22 design grid.
    // No machine-dependent font rasterizer, fitting or example selection.
    static readonly int[][][] Glyphs={
        new[]{new[]{8,0, 12,1, 15,5, 16,11, 15,17, 12,21, 8,22, 4,21, 1,17, 0,11, 1,5, 4,1, 8,0}},
        new[]{new[]{4,5, 9,0, 9,22},new[]{4,22,14,22}},
        new[]{new[]{0,5, 2,2, 6,0, 11,0, 15,3, 16,6, 14,10, 0,22, 16,22}},
        new[]{new[]{0,3, 4,0, 11,0, 15,3, 15,7, 12,10, 7,11, 12,11, 16,14, 16,18, 12,22, 4,22, 0,19}},
        new[]{new[]{12,22, 12,0, 0,15, 16,15}},
        new[]{new[]{15,0, 2,0, 1,10, 6,8, 11,8, 15,11, 16,16, 14,20, 10,22, 4,22, 0,19}},
        new[]{new[]{14,2, 10,0, 6,1, 2,5, 0,12, 1,18, 5,22, 11,22, 15,19, 16,14, 13,10, 8,9, 4,10, 0,14}},
        new[]{new[]{0,0, 16,0, 5,22}},
        new[]{new[]{8,11, 3,9, 1,6, 2,2, 6,0, 10,0, 14,2, 15,6, 13,9, 8,11, 3,12, 0,16, 1,20, 5,22, 11,22, 15,20, 16,16, 13,12, 8,11}},
        new[]{new[]{2,20, 6,22, 10,21, 14,17, 16,10, 15,4, 11,0, 5,0, 1,3, 0,8, 3,12, 8,13, 12,12, 16,8}}
    };
    static int[] Raster(int d){
        const int side=112;
        bool[] mask=new bool[side*side];
        foreach(int[] path in Glyphs[d])for(int i=2;i<path.Length;i+=2){
            int ax=24+4*path[i-2],ay=12+4*path[i-1],dx=4*(path[i]-path[i-2]),dy=4*(path[i+1]-path[i-1]);
            int length=dx*dx+dy*dy;
            for(int y=0;y<side;y++)for(int x=0;x<side;x++){
                double u=x+.5-ax,v=y+.5-ay;
                double f=Math.Max(0,Math.Min(1,(u*dx+v*dy)/length));
                u-=f*dx;v-=f*dy;
                if(u*u+v*v<=25)mask[y*side+x]=true;
            }
        }
        return Model.Fit(mask,side);
    }
    public readonly FixedTrace[] Prototypes=new FixedTrace[10];
    public FixedEdges(){
        for(int d=0;d<10;d++)Prototypes[d]=Extract(Raster(d));
    }
    public static int Pixel(int[] input,int x,int y){
        return x<0||x>=28||y<0||y>=28?0:input[y*28+x];
    }
    static FixedTrace Extract(int[] image){
        if(image.Length!=784)throw new ArgumentException("28 x 28");
        var t=new FixedTrace(image);
        for(int c=0;c<8;c++){
            int[] kernel=Kernels[c];
            for(int y=0;y<28;y++)for(int x=0;x<28;x++){
                int a=0;
                for(int k=0;k<9;k++)a+=kernel[k]*Pixel(image,x+k%3-1,y+k/3-1);
                t.Response[c*784+y*28+x]=Math.Max(0,a);
            }
            for(int y=0;y<3;y++)for(int x=0;x<3;x++){
                int sum=0;
                for(int row=Bounds[y];row<Bounds[y+1];row++)
                    for(int col=Bounds[x];col<Bounds[x+1];col++)sum+=t.Response[c*784+row*28+col];
                int area=(Bounds[y+1]-Bounds[y])*(Bounds[x+1]-Bounds[x]);
                t.Means[c*9+y*3+x]=(double)sum/area;
            }
        }
        return t;
    }
    public static double Dot(double[] a,double[] b){
        double s=0;for(int i=0;i<72;i++)s+=a[i]*b[i];return s;
    }
    public FixedTrace Run(int[] image){
        var t=Extract(image);
        double norm=Dot(t.Means,t.Means);
        for(int d=0;d<10;d++){
            double[] p=Prototypes[d].Means;
            double denom=Math.Sqrt(norm*Dot(p,p));
            double cosine=denom==0?0:Math.Min(1,Dot(t.Means,p)/denom);
            t.Scores[d]=(int)Math.Round(cosine*10000,MidpointRounding.AwayFromZero);
        }
        var rank=Enumerable.Range(0,10).OrderByDescending(d=>t.Scores[d]).ThenBy(d=>d).ToArray();
        t.First=rank[0];t.Second=rank[1];return t;
    }
}
