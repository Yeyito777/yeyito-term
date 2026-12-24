/* grab DISPLAY FILE.ppm: a picture of the screen.
 * grab DISPLAY X Y H SECONDS [MS]: each change of a column of pixels: time ms, row number at the top edge, y of the first edge */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e3+t.tv_nsec/1e6;}
static int num(unsigned long p){int r=p>>16&255,g=p>>8&255,b=p&255; if(b<195||b>205)return -1; return (r-9)/2+(g+5)/20*120;}
int main(int c,char**v){Display*d=XOpenDisplay(v[1]);if(!d)return 1;
 if(c==3){int w=DisplayWidth(d,0),h=DisplayHeight(d,0);XImage*i=XGetImage(d,DefaultRootWindow(d),0,0,w,h,AllPlanes,ZPixmap);FILE*f=fopen(v[2],"w");if(!i||!f)return 1;
  fprintf(f,"P6 %d %d 255\n",w,h);for(int y=0;y<h;y++)for(int x=0;x<w;x++){unsigned long p=XGetPixel(i,x,y);putc(p>>16&255,f);putc(p>>8&255,f);putc(p&255,f);}return fclose(f)!=0;}
 int x=atoi(v[2]),y=atoi(v[3]),h=atoi(v[4]);double end=now()+atof(v[5])*1e3;
 unsigned long last[1200]={0},cur[1200];double prev=0;
 while(now()<end){XImage*i=XGetImage(d,DefaultRootWindow(d),x,y,1,h,AllPlanes,ZPixmap);double t=now();
  for(int k=0;k<h;k++)cur[k]=XGetPixel(i,0,k)&0xffffff;XDestroyImage(i);
  if(memcmp(cur,last,h*sizeof*cur)){int a=num(cur[0]),e=1;while(e<h&&num(cur[e])==a)e++;int hole=0,m=num(cur[e]);
   for(int k=e;k<h;k++){int n=num(cur[k]);if(n!=m&&n!=m+1)hole++;m=n;}
   printf("%.3f %d %d %d %.3f\n",t,a,e,hole,t-prev);memcpy(last,cur,h*sizeof*cur);if(c>6)fflush(stdout);}
  prev=t;struct timespec s={0,c>6?atoi(v[6])*1000000:400000};nanosleep(&s,0);}
 printf("%.3f -2 0 0 0\n",now());
}
