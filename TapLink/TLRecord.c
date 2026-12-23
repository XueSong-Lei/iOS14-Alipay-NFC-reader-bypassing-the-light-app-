#include "TLRecord.h"

static int eq(const char *a,const char *b) {
    while (*a && *a == *b) { a++; b++; }
    return *a == *b;
}
static char lower(char x) { return x>='A' && x<='Z' ? (char)(x+32) : x; }
static int letter(char x) { return lower(x)>='a' && lower(x)<='z'; }
static int digit(char x) { return x>='0' && x<='9'; }
static int hex(char x) { return digit(x) || (lower(x)>='a' && lower(x)<='f'); }
static void fail(TLReading *out, TLResult reason) {
    out->result = reason;
    out->url[0] = 0;
    if (reason != TLOtherSite) out->host[0]=0;
}
void TLClear(TLReading *out) {
    volatile unsigned char *p=(volatile unsigned char *)out;
    for(unsigned long i=0;i<sizeof(*out);i++) p[i]=0;
}
static int startsHTTPS(const unsigned char *p, unsigned long n) {
    if(n<8) return 0;
    for(int i=0;i<8;i++) if(lower((char)p[i])!="https://"[i]) return 0;
    return 1;
}
static int isTarget(const char *h, unsigned long n) {
    const unsigned int len=sizeof("alipay.com")-1;
    return n>=len && (n==len || h[n-len-1]=='.') && eq(h+n-len,"alipay.com");
}
/* Only URI identifier codes 0x00, 0x02, 0x04 can describe an HTTPS destination.
   Copy the exact path and query. Do not rebuild a terminal's transaction parameters. */
static void candidate(TLReading *out, unsigned prefix, const unsigned char *raw, unsigned long n) {
    if(out->result != TLNone && out->result != TLFound) return;
    if(!n || n>TL_MAX || !raw || !(prefix==0 || prefix==2 || prefix==4)) {
        fail(out,TLInvalid); return;
    }
    char url[TL_MAX+1];
    const char *pre = prefix==2 ? "https://www." : (prefix==4 ? "https://" : "");
    unsigned long size=0;
    while(pre[size]) {url[size]=pre[size]; size++;}
    if(n>TL_MAX-size) {fail(out,TLInvalid);return;}
    for(unsigned long i=0;i<n;i++) {
        unsigned char ch=raw[i];
        if(ch<33 || ch>126 || ch=='\\' || ch=='"' || ch=='<' || ch=='>' ||
           ch=='{' || ch=='}' || ch=='|' || ch=='^' || ch==96) {
            fail(out,TLInvalid);return;
        }
        if(ch=='%' && (i+2>=n || !hex(raw[i+1]) || !hex(raw[i+2]) ||
          (raw[i+1]=='0' && (raw[i+2]=='0' || lower(raw[i+2])=='a' || lower(raw[i+2])=='d')))) {
            fail(out,TLInvalid);return;
        }
        url[size++]=(char)ch;
    }
    url[size]=0;
    if(!startsHTTPS((const unsigned char*)url,size)){ fail(out,TLInvalid); return; }
    char host[254];
    unsigned long hl=0, label=0, pos=8;
    for(;pos<size && url[pos]!='/' && url[pos]!='?' && url[pos]!='#';pos++) {
        char c=lower(url[pos]);
        if(hl>=sizeof(host)-1) {fail(out,TLInvalid);return;}
        if(c=='.') {
            if(!label || host[hl-1]=='-') {fail(out,TLInvalid);return;}
            label=0;
        } else {
            if(!(letter(c)||digit(c)||(c=='-' && label)) || ++label>63) {
                fail(out,TLInvalid);return;
            }
        }
        host[hl++]=c;
    }
    if(!label || host[hl-1]=='-') {fail(out,TLInvalid);return;}
    host[hl]=0;
    if(out->result==TLFound) {
        if(!eq(out->url,url)) fail(out,TLAmbiguous);
        return;
    }
    for(unsigned long j=0;j<=hl;j++)out->host[j]=host[j];
    if(!isTarget(host,hl)){fail(out,TLOtherSite);return;}
    if(pos==size || (url[pos]=='/' && pos+1==size)) {fail(out,TLInvalid);return;}
    for(unsigned long j=0;j<=size;j++)out->url[j]=url[j];
    out->result=TLFound;
}

static void record(TLReading *, unsigned, const unsigned char *, unsigned long,
                   const unsigned char *, unsigned long, unsigned);
/* A Smart Poster contains a small nested message. Permit one level, no chunks. */
static void poster(TLReading *out,const unsigned char *p,unsigned long n) {
    unsigned long i=0;
    if(n>TL_MAX || n<3){fail(out,TLInvalid);return;}
    while(i<n) {
        int first=i==0;
        if(n-i<3)break;
        unsigned flags=p[i++], nt=p[i++];
        if((!!(flags&128))!=first || (flags&32))break;
        unsigned long np=0;
        unsigned bytes=flags&16 ? 1:4;
        if(n-i<bytes)break;
        while(bytes--)np=(np<<8)|p[i++];
        unsigned ni=0;
        if(flags&8){ if(i>=n)break; ni=p[i++]; }
        if(n-i<nt+ni)break;
        const unsigned char *t=p+i; i+=nt+ni;
        if(np>n-i)break;
        record(out,flags&7,t,nt,p+i,np,1);
        i+=np;
        if(flags&64){if(i==n)return;break;}
    }
    fail(out,TLInvalid);
}
static void record(TLReading *out, unsigned tnf, const unsigned char *t, unsigned long nt,
                   const unsigned char *p, unsigned long np, unsigned depth) {
    if(++out->records>64 || (nt && !t) || (np && !p)) {fail(out,TLInvalid);return;}
    if(tnf==3) { candidate(out,0,t,nt); return; } /* absolute URI in type field */
    if(tnf!=1 || !nt) return;   /* Android / other application records are metadata */
    if(nt==1 && t[0]=='U') {
        if(np<2){fail(out,TLInvalid);return;}
        candidate(out,p[0],p+1,np-1);
    } else if(nt==1 && t[0]=='T' && np && !depth && !(p[0]&0xc0)) {
        unsigned skip=1+(p[0]&63);
        if(skip<np && startsHTTPS(p+skip,np-skip)) candidate(out,0,p+skip,np-skip);
    } else if(nt==2 && t[0]=='S' && t[1]=='p') {
        if(depth){fail(out,TLInvalid); return;}
        poster(out,p,np);
    }
}
void TLAdd(TLReading *out,unsigned tnf,const unsigned char *type,unsigned long nt,
           const unsigned char *payload,unsigned long np) {
    record(out,tnf,type,nt,payload,np,0);
}
