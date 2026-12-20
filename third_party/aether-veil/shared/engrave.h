// SPDX-License-Identifier: MIT
// Independent analytic geometry for Aether Veil. Local coordinates use a
// 1280 x 720 viewport. All moving data comes from the AetherLang register.
#pragma once
#include <stdint.h>
#include <math.h>
#include <string.h>
#include <stdio.h>
#define AV_PI 3.14159265358979323846f
#define AV_TAU 6.28318530717958647692f
enum { AVCAP=32768 };
typedef struct {float x,y;} AVPt;
typedef struct {float x0,y0,x1,y1,r,g,b,width;} AVStroke;
typedef struct {
    AVStroke *line; int n;
    const float *q;
    float scale,ox,oy,W,H,angle,theta,omega,breath,tide;
    int portrait,stage; float morph,wide,phase,twist;
} AVMap;
enum InkColor { SILVER,AMBER,COBALT,INDIGO,BRASS,ICE,VERMILION };
static const float inkTable[7][3]={{.847f,.91f,1.f},{1.f,.682f,.319f},{.19f,.47f,1.f},{.49f,.48f,.87f},{.89f,.71f,.43f},{.55f,.81f,1.f},{1.f,.217f,.18f}};
static inline AVPt pt(float x,float y){AVPt p={x,y};return p;}
static inline AVPt addp(AVPt p,AVPt t){return pt(p.x+t.x,p.y+t.y);}
static inline AVPt mixp(AVPt a,AVPt b,float t){return pt(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t);}
static inline AVPt polar(AVPt p,float r,float a){return pt(p.x+r*cosf(a),p.y+r*sinf(a));}
static inline float av_sq(float x){return x*x;}
static inline float beat(float x){x=fmaxf(0.f,cosf(x));x*=x;x*=x;x*=x;return x*x*x*x;}
static inline float prob(const AVMap *m,int i){float q=m->q[32+(i&31)];return q/(.036f+q);}
static inline void edge(AVMap *m,AVPt a,AVPt b,int color,float brightness,float width){
    if(m->n>=AVCAP||!(brightness>0.f&&width>0.f))return;
    float x=m->ox+a.x*m->scale, y=m->oy+a.y*m->scale, u=m->ox+b.x*m->scale,v=m->oy+b.y*m->scale;
    if(fmaxf(x,u)<-18||fmaxf(v,y)<-18||fminf(x,u)>m->W+18||fminf(y,v)>m->H+18)return;
    const float *c=inkTable[color];
    AVStroke e={x,y,u,v,brightness*c[0],brightness*c[1],brightness*c[2],width*m->scale};
    m->line[m->n++]=e;
}
static inline void arc(AVMap *m,AVPt p,float radius,float a,float sweep,int c,float gain,float width){
    int n=(int)(fabsf(sweep)*sqrtf(fmaxf(4.f,m->scale*radius)*1.22f)+1.f);
    if(n>700)n=700;
    float da=sweep/n;float cs=cosf(da),sn=sinf(da);
    AVPt r=polar(pt(0,0),radius,a);
    for(int i=0;i<n;i++){
        AVPt v=pt(r.x*cs-r.y*sn,r.x*sn+r.y*cs);
        edge(m,addp(p,r),addp(p,v),c,gain,width);
        r=v;
    }
}
static inline void ring(AVMap *m,AVPt p,float radius,int c,float gain,float width){arc(m,p,radius,0,AV_TAU,c,gain,width);}
static inline AVPt plane(AVPt p,float x,float y,float a){float c=cosf(a),s=sinf(a);return pt(p.x+c*x-s*y,p.y+c*y+s*x);}
static inline void oval(AVMap *m,AVPt p,float rx,float ry,float a,int c,float power,float width){
    int n=(int)(AV_TAU*sqrtf(fmaxf(16.f,rx*m->scale*1.21f)))+6;
    AVPt last=plane(p,rx,0,a);
    for(int j=1;j<=n;j++){float u=j*AV_TAU/n;AVPt now=plane(p,rx*cosf(u),ry*sinf(u),a);edge(m,last,now,c,power,width);last=now;}
}
static inline void facet(AVMap *m,AVPt p,int sides,int jump,float radius,float a,int c,float power,float width){
    for(int i=0;i<sides;i++)edge(m,polar(p,radius,a+AV_TAU*i/sides),polar(p,radius,a+AV_TAU*(i+jump)/sides),c,power,width);
}
static inline void ticks(AVMap *m,AVPt p,float rad,float az,int count,int major,int c,float power){
    for(int i=0;i<count;i++){
        float a=az+i*AV_TAU/count;int full=i%major==0;
        edge(m,polar(p,rad,a),polar(p,rad-(full?11.f:4.5f)*fminf(1.f,rad/165.f),a),c,power*(full?1.4f:.69f),full?.8f:.52f);
    }
}
static inline void star(AVMap *m,AVPt p,float r,int c,float power){
    edge(m,p,p,c,.022f*power,11.f*r);
    edge(m,p,p,c,.146f*power,r*4.5f);
    edge(m,p,p,SILVER,power*3.6f,r*1.36f);
    if(r>.92f){
        edge(m,pt(p.x-4.2f*r,p.y),pt(p.x+4.2f*r,p.y),c,.176f*power,.73f);
        edge(m,pt(p.x,p.y-5.1f*r),pt(p.x,p.y+5.1f*r),c,.146f*power,.71f);
    }
}
static inline void flow(AVMap *m,AVPt a,AVPt b,float phase,int c,float strength){
    float v=.5f+.5f*sinf(phase);
    edge(m,a,b,SILVER,.125f*strength,.5f);
    edge(m,mixp(a,b,fmaxf(0.f,v-.069f)),mixp(a,b,fminf(1,v+.069f)),c,.218f*strength,.61f);
    star(m,mixp(a,b,v),.76f,c,strength*.42f);
}
// A small vector hand for actual mathematical labels. Pairs are (x,y).
static inline const char *strokes(char k){
    switch(k){
    case 'A': return "062046.1343"; case 'B':return "060030414223033444353606";case 'C':return "4130100105163645";
    case 'D':return "06002041453606";case 'E':return "40000646.0333";case 'F':return "400006.0333";
    case 'G':return "41301001051636454323";case 'H':return "0006.4046.0343";case 'I':return "0040.2026.0646";
    case 'J':return "104045361605";case 'K':return "0006.400346";case 'L':return "000646";
    case 'M':return "0600234046";case 'N':return "06004640";case 'O':case '0':return "103041453616050110";
    case 'P':return "06003041423303";case 'Q':return "103041453616050110.2446";case 'R':return "06003041423303.2346";
    case 'S':return "413010010213334445361605";case 'T':return "0040.2026";case 'U':return "000516364540";
    case 'V':return "002640";case 'W':return "0006234640";case 'X':return "0046.0640";case 'Y':return "002326.4023";
    case 'Z':return "00400646";case '1':return "112026.1636";case '2':return "01103041420646";
    case '3':return "003041422344453606";case '4':return "36300444";case '5':return "400003334445361605";
    case '6':return "413010010516364544331303";case '7':return "004016";case '8':return "133342413010010213041636454433";
    case '9':return "43130301103041453606";case '.':return "2526";case ',':return "2517";case ':':return "2122.2425";
    case '=':return "0242.0444";case '-':return "0343";case '+':return "0343.2125";case '*':return "1245.1542.2126";
    case '|':return "2026";case '/':return "0640";case '[':return "30101636";case ']':return "10303616";
    case '(':return "30121537";case ')':return "10323517";case '^':return "032043";case ';':return "2122.2517";
    case '>':return "104316";case '<':return "300336";case '_':return "0646";default:return "";
    }
}
static inline void script(AVMap *m,AVPt p,float radius,float angle,float size,const char *text,int c,float gain){
    float scale=size/6.f;
    for(int i=0;text[i];i++){
        const char *v=strokes(text[i]);
        float d=6.85f*scale*i;float a=radius?angle+d/radius:angle;
        AVPt base=radius?polar(p,radius,a):polar(p,d,a);
        AVPt last=pt(0,0);int started=0;
        while(*v){
            if(*v=='.'){started=0;v++;continue;}
            AVPt next=plane(base,(v[0]-'0'-2)*scale,(v[1]-'0'-3)*scale,a+(radius?AV_PI*.5f:0.f));
            if(started)edge(m,last,next,c,gain,.56f*scale);
            v+=2;started=1;last=next;
        }
    }
}
// This is a continuous family of immersions of the unit circle, never a
// crossfade. Every vertex, tick and satellite follows its material coordinate.
static inline AVPt loomCurve(const AVMap *m,int kind,float t,float r,float tier){
    float co=cosf(t),si=sinf(t),p=m->phase;
    float x=0,y=0;
    float amp=.95f+.05f*m->breath;
    float b=m->tide;
    float wide=m->wide;
    switch(kind){
        case 0: { // Twelve gates and a six-lobed, counter-rotating iris.
            float rad=(251.f+13.f*cosf(6.f*t+p)+tier*9.f*cosf(12.f*t-p))*r;
            x=co*rad;y=si*rad;
            break;
        }
        case 1: { // A split-wing caustic. Arms pull the rim out at four folds.
            float frill=.94f-.107f*cosf(4.f*t)+.035f*cosf(10.f*t+2.f*p);
            x=wide*co*(334.f+61.f*si+16.f*cosf(6.f*t))*r*frill;
            y=si*(53.f+383.f*co*co+19.f*tier)*r*frill+49.f*r*cosf(2.f*t)+13.f*tier;
            break;
        }
        case 2: { // A twelve-petal lotus, in two interlocking whorls.
            float f=6.f*t+1.2f*tier+.27f*b;
            float rad=(203.f+79.f*cosf(f)+9.f*cosf(2.f*f))*r;
            float z=t+.11f*sinf(f)*r;
            x=cosf(z)*rad;y=sinf(z)*rad;
            break;
        }
        case 3: { // A lemniscate threaded through a pair of countershafts.
            float z=.118f*amp+.071f*tier;
            x=wide*302.f*r*co;
            y=203.f*r*sinf(2.f*t)+si*(23.f+tier*56.f);
            return plane(pt(0,0),x,y,-z);
        }
        case 4: { // Faceted vault with long cardinal rays.
            float k=1.f/(fabsf(co)+fabsf(si)+.001f);
            float rad=(284.f*k+31.f*cosf(8.f*t+.41f*tier)+11.f*amp)*r;
            x=co*rad*1.083f;y=si*rad*.95f;
            break;
        }
        default: { // Threefold orbital rosette.
            float k=tier*1.78f+.74f;
            x=(224.f*co+73.f*cosf(-2.f*t+k))*r;
            y=(224.f*si+73.f*sinf(-2.f*t+k))*r;
            break;
        }
    }
    return pt(x,y);
}
static inline AVPt loomPoint(const AVMap *m,float t,float r,float tier){
    AVPt a=loomCurve(m,m->stage,t,r,tier),b=loomCurve(m,(m->stage+1)%6,t,r,tier);
    AVPt p=mixp(a,b,m->morph);
    float theta=m->twist+.034f*sinf(m->phase*2.f+3.f*tier)+.014f*tier;
    if(m->portrait)theta+=AV_PI*.5f;
    return plane(pt(0,0),p.x,p.y,theta);
}
static inline void conduit(AVMap *m,float r,float shift,float tier,float begin,float sweep,int pieces,int c,float gain,float w){
    AVPt prev=loomPoint(m,begin+shift,r,tier);
    for(int i=1;i<=pieces;i++){
        float a=begin+sweep*i/pieces;
        AVPt next=loomPoint(m,a+shift,r,tier);
        float wave=.55f+.45f*sinf(3*a+m->omega*2.f+tier);
        float glint=beat(a-m->omega*2.f+tier);
        edge(m,prev,next,c,gain*(.67f+.43f*wave+.87f*glint),w);
        prev=next;
    }
}
static inline void petal(AVMap *m,AVPt root,AVPt tip,float bend,float power,int tone,float breadth){
    AVPt mid=mixp(root,tip,.51f);
    AVPt control=pt(mid.x+(tip.y-root.y)*bend,mid.y-(tip.x-root.x)*bend);
    AVPt prev=root;
    for(int i=1;i<=28;i++){
        float k=i/28.f;
        AVPt v=mixp(mixp(root,control,k),mixp(control,tip,k),k);
        edge(m,prev,v,tone,power*(.52f+.48f*sinf(k*AV_PI)),breadth);
        prev=v;
    }
}
static inline void glyphTrack(AVMap *m,float u,float radius,const char *s,float gain){
    // Use the arclength metric of the living contour to space the letters.
    const float size=4.81f;
    for(int i=0;s[i];i++){
        AVPt a=loomPoint(m,u,radius,0),b=loomPoint(m,u+.006f,radius,0);
        float dx=b.x-a.x,dy=b.y-a.y;
        float speed=hypotf(dx,dy)/.006f;
        if(speed>115.f){
            char x[]={s[i],0};
            script(m,a,0,atan2f(dy,dx),size,x,ICE,gain*fminf(1.f,(speed-115.f)/64.f));
        }
        u+=size*1.19f/fmaxf(115.f,speed);
    }
}
static inline void almanac(AVMap *m){
    float t=m->phase,delta=.21f*m->q[2],key=m->omega*2;
    AVPt hub=pt(0,0);
    // The outer clockwork. Tracks bend as whole curves; none are textures.
    conduit(m,1.00f,0,0,0,AV_TAU,720,SILVER,.46f,.87f);
    conduit(m,1.026f,0,0,0,AV_TAU,672,ICE,.255f,.62f);
    conduit(m,.95f,0,0,0,AV_TAU,640,SILVER,.242f,.61f);
    conduit(m,1.16f,0,-.35f,0,AV_TAU,540,ICE,.078f,.52f);
    conduit(m,.8f,0,-.8f,0,AV_TAU,480,BRASS,.33f,.68f);
    conduit(m,.817f,0,-.78f,0,AV_TAU,480,AMBER,.16f,.51f);
    conduit(m,.68f,0,.83f,0,AV_TAU,480,COBALT,.265f,.65f);
    conduit(m,.49f,0,.5f,0,AV_TAU,402,SILVER,.26f,.58f);
    for(int j=0;j<6;j++){
        float start=j*AV_TAU/6.f+.1f+t;
        conduit(m,1.072f,0,0,start,.686f,110,SILVER,.3f,.61f);
        conduit(m,1.095f,0,0,start+.145f,.655f,105,ICE,.174f,.54f);
        conduit(m,1.108f,0,0,start+.11f,.49f,86,COBALT,.18f,.51f);
    }
    for(int j=0;j<192;j++){
        float a=j*AV_TAU/192.f+delta*.13f;
        AVPt x=loomPoint(m,a,.993f,0);
        AVPt y=loomPoint(m,a,j%8==0?.932f:.972f,0);
        edge(m,x,y,j%8==0?AMBER:SILVER,j%8==0?.63f:.285f,j%8==0?.81f:.52f);
    }
    glyphTrack(m,3.77f+.09f*m->breath,1.052f,"RX  RY  RZ   CP(A)   Z = COS(A)",.532f);
    glyphTrack(m,.64f+delta*.33f,1.052f,"QFT  P(K) = |SUM(A*EXP(I*T))|^2 / N",.547f);
    glyphTrack(m,2.02f-delta*.33f,.865f,"TRACE(RHO)=1    N=256",.475f);
    // Twelve invariant junctions. Opposing chords thread the inner petals.
    AVPt outer[12],inner[12],bead[12];
    float sweep=.094f*m->q[4]+.052f*sinf(t*3.f);
    for(int j=0;j<12;j++){
        float phi=j*AV_PI/6.f;
        outer[j]=loomPoint(m,phi+sweep,1.f,0);
        inner[j]=loomPoint(m,phi-sweep,.69f,.55f);
        bead[j]=loomPoint(m,phi+.11f*m->q[2],.838f,-.35f);
    }
    for(int j=0;j<12;j++){
        float az=j*AV_PI/6.f;
        float q=prob(m,j*2+6);
        float impact=beat(key-az),arrival=beat(key-az-.39f);
        AVPt x=outer[j],y=inner[j];
        edge(m,x,outer[(j+4)%12],ICE,.149f+.156f*arrival,.59f);
        edge(m,y,inner[(j+5)%12],BRASS,.182f+.228f*impact,.56f);
        edge(m,x,inner[(j+2)%12],SILVER,.146f,.51f);
        if(j%2==0)flow(m,x,bead[(j+7)%12],key+az,ICE,.89f);
        AVPt root=polar(hub,29.f+7.f*m->tide,az+.21f*m->q[2]);
        float k=.28f+.155f*sinf(3.f*t+az)+.053f*q;
        petal(m,root,y,k,.311f+.15f*arrival,ICE,.708f);
        petal(m,root,y,-k,.26f+.17f*arrival,SILVER,.59f);
        petal(m,polar(hub,49,az),x,.17f+delta,.148f,COBALT,.48f);
        float radius=(j%2==0?18.f:10.f)+q*7.f+impact*3.5f;
        float spin=(j%2==0?key:-key)+az;
        ring(m,x,radius,SILVER,.385f,.79f);ring(m,x,radius*.85f,ICE,.213f,.54f);
        if(j%2==0){
            facet(m,x,6,2,radius*.76f,spin*.5f,AMBER,.35f,.63f);
            arc(m,x,radius+3,spin,4.57f,BRASS,.42f,.67f);
            star(m,polar(x,radius+3,spin),1.f,AMBER,.84f);
        }
        star(m,x,1.53f+1.08f*impact,j%2?COBALT:AMBER,.73f+.54f*impact);
        star(m,y,1.08f+arrival,ICE,.6f+.74f*arrival);
        ring(m,bead[j],3.4f+q*1.6f,BRASS,.478f,.63f);
        float prog=(sinf(key-az)/.39f);
        prog=fmaxf(0,fminf(1,prog));
        star(m,mixp(x,y,prog),1.38f,AMBER,.85f*beat(key-az-.17f));
    }
    // Counterweights extend the network into the margins on a wide display.
    float extent=fmaxf(m->W,m->H)/m->scale;
    for(int j=0;j<6;j++){
        float sign=(j%2==0)?1.f:-1.f;
        float y=197.f*(j/2-1)+42.f*sinf(t+2.f*j);
        float x=sign*(extent*(.353f+.058f*cosf(2*t+j))+17.f*m->tide);
        AVPt pos=m->portrait?pt(-y,x):pt(x,y);
        float r=16.f+29.f*prob(m,j+2)+14.f*(1.f+sinf(t+j));
        float rot=t*(j%2?-2:2)+j;
        float gain=fminf(1.f,fmaxf(.12f,(extent-751.f)/480.f));
        AVPt linked=outer[(j*2+2)%12];
        edge(m,pos,linked,SILVER,.116f*gain,.58f);
        edge(m,pos,bead[(j*2+4)%12],ICE,.091f*gain,.55f);
        ring(m,pos,r,ICE,.21f*gain,.62f);ring(m,pos,r+3,SILVER,.17f*gain,.47f);
        arc(m,pos,r*1.36f,rot,3.33f,ICE,.198f*gain,.58f);
        oval(m,pos,r*.94f,r*.49f,rot,ICE,.29f*gain,.59f);
        facet(m,pos,7,3,r*.81f,rot*.5f,BRASS,.16f*gain,.5f);
        star(m,polar(pos,r,rot),1.64f,ICE,gain);
        star(m,pos,1.87f,j%2==0?AMBER:ICE,.82f*gain);
    }
    for(int j=0;j<3;j++){
        float rad=376.f+j*9.+7.f*m->q[6];
        for(int k=0;k<4;k++)arc(m,hub,rad,k*AV_PI*.5f+t+.047f*j,1.f+.14f*sinf(t+j),ICE,.16f,.56f);
    }
    for(int i=0;i<192;i++){
        AVPt x=polar(hub,351.f+8.f*m->breath+7.f*cosf(t+6.f*AV_TAU*i/192.f),AV_TAU*i/192.f+delta);
        edge(m,x,x,SILVER,.40f,.98f);
    }
    float pulse=.5f+.5f*m->q[4];
    for(int i=0;i<3;i++){
        float radius=32.f+7.f*i+6.f*pulse;
        ring(m,hub,radius,i==0?AMBER:ICE,i==1?.47f:.25f,.76f);
        arc(m,hub,radius-3.f,key+i*2.09f,1.69f,BRASS,.59f,.89f);
        facet(m,hub,4,1,radius*.85f,delta+i*AV_PI/6.f,ICE,.33f,.73f);
    }
    star(m,hub,4.4f+1.9f*pulse,COBALT,1.f+.68f*pulse);
    ring(m,hub,14.f+4.f*pulse,SILVER,.42f,.66f);
    for(int i=0;i<4;i++){
        AVPt pt1=loomPoint(m,t*2.f+i*AV_PI*.5f,1.025f,0);
        for(int l=1;l<=13;l++){
            AVPt pt2=loomPoint(m,t*2.f+i*AV_PI*.5f-.007f*l,1.025f,0);
            edge(m,pt1,pt2,i%2?COBALT:AMBER,.728f*(1-l/14.f),1.41f);pt1=pt2;
        }
        star(m,loomPoint(m,t*2.f+i*AV_PI*.5f,1.025f,0),2.15f,i%2?COBALT:AMBER,1.75f);
    }
}
static inline int engrave(AVStroke *out,int style,float width,float height,const float *q){
    AVMap state;
    memset(&state,0,sizeof(state));AVMap *m=&state;
    m->line=out;m->q=q;m->W=width;m->H=height;m->portrait=width<height;
    m->scale=fminf(width,height)/720.f;
    m->ox=width*.5f;m->oy=height*.5f;
    m->wide=fminf(1.46f,.943f*fmaxf(width,height)/fminf(width,height));
    float p=atan2f(q[1],q[0])+.49f;if(p<0)p+=AV_TAU;
    m->phase=p;m->omega=p;float u=p*6.f/AV_TAU;m->stage=(int)u%6;
    float f=u-floorf(u);
    m->morph=f*f*(3.f-2.f*f);
    m->twist=.22f*sinf(2.f*p)-.117f*sinf(3.f*p);
    m->breath=.74f*q[4]+.26f*q[18];m->tide=.7f*q[0]+.3f*q[64];
    if(style==13)almanac(m);
    return m->n;
}
