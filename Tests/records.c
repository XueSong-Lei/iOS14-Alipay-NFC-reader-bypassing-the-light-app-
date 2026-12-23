/* From project root run cc -std=c11 -Wall -Wextra Tests/records.c TapLink/TLRecord.c -o records && ./records */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "../TapLink/TLRecord.h"
static TLReading sample;
static int checks;
#define ASSERT(v) do {++checks;if(!(v)){printf("failed at line %d\n",__LINE__);exit(1);}}while(0)
static void uri(const char *s, unsigned char code) {
    unsigned char raw[TL_MAX+10]={0};
    unsigned long n = (unsigned long)strlen(s);
    ASSERT(n+1<sizeof(raw));
    raw[0]=code;
    memcpy(raw+1,s,n);
    TLAdd(&sample,1,(const unsigned char*)"U",1,raw,n+1);
}
static void example(const char *s, TLResult expected) {
    TLClear(&sample);
    uri(s,0);
    ASSERT(sample.result==expected);
    if(expected!=TLFound)ASSERT(sample.url[0]==0);
}
int main(void) {
    /* Synthetic strings only. No transactions or outbound requests. */
    const char *paper="render.alipay.com/p/s/ulink/sn?s=dc&scheme=DEMO%252FTEST%26A%3DB";
    TLAdd(&sample,4,(const unsigned char*)"android.com:pkg",15,(const unsigned char*)"example",7);
    uri(paper,4);
    ASSERT(sample.records==2 && sample.result==TLFound);
    ASSERT(strcmp(sample.url+8,paper)==0 && strcmp(sample.host,"render.alipay.com")==0);
    uri(paper,4); ASSERT(sample.result==TLFound);
    TLAdd(&sample,4,(const unsigned char*)"vendor:other",12,0,0);
    ASSERT(sample.result==TLFound);
    uri("qr.alipay.com/TEST",4);ASSERT(sample.result==TLAmbiguous && !sample.url[0]);
    for(unsigned int i=0;i<25;i++){
        char demo[96];
        snprintf(demo,sizeof(demo),"https://nfc.alipay.com/example?ticket=DEMO-%u&k=%%2B%%3D",i);
        example(demo,TLFound);
        ASSERT(!strcmp(sample.url,demo));
        TLClear(&sample);
        ASSERT(sample.result==TLNone && !sample.url[0] && !sample.host[0]);
    }
    example("https://QR.Alipay.COM/demo?literal=a+b%2BC", TLFound);
    ASSERT(!strcmp(sample.host,"qr.alipay.com"));
    example("https://alipay.com/x", TLFound);
    example("https://www.alipay.com.example.org/test",TLOtherSite);
    example("https://notalipay.com/test",TLOtherSite);
    example("https://alipay.com@evil.example/test",TLInvalid);
    example("https://user:pass@qr.alipay.com/test",TLInvalid);
    example("https://qr.alipay.com:1234/test",TLInvalid);
    example("https://.alipay.com/test",TLInvalid);
    example("https://bad-.alipay.com/test",TLInvalid);
    example("https://qr.alipay.com./test",TLInvalid);
    example("https://qr.alipay.com\\@evil.example/test",TLInvalid);
    example("https://qr.alipay.com/%0a",TLInvalid);
    example("https://qr.alipay.com/%0D",TLInvalid);
    example("https://qr.alipay.com/%x0",TLInvalid);
    example("https://qr.alipay.com/%",TLInvalid);
    example("http://qr.alipay.com/test",TLInvalid);
    example("alipays://example/open",TLInvalid);
    example("https://qr.alipay.com/",TLInvalid);
    example("https://qr.alipay.com/a b",TLInvalid);
    TLClear(&sample);
    const unsigned char text[]="\002enhttps://qr.alipay.com/demo";
    TLAdd(&sample,1,(const unsigned char*)"T",1,text,sizeof(text)-1);
    ASSERT(sample.result==TLFound);
    TLClear(&sample);
    const unsigned char absolute[]="https://qr.alipay.com/absolute";
    TLAdd(&sample,3,absolute,sizeof(absolute)-1,0,0);
    ASSERT(sample.result==TLFound);
    const unsigned char sp[]={0xd1,1,16,'U',4,'q','r','.','a','l','i','p','a','y','.','c','o','m','/','a'};
    TLClear(&sample);
    TLAdd(&sample,1,(const unsigned char*)"Sp",2,sp,sizeof(sp));
    ASSERT(sample.result==TLFound && !strcmp(sample.url,"https://qr.alipay.com/a"));
    for(unsigned int i=0;i<sizeof(sp);i++){
        TLClear(&sample);
        TLAdd(&sample,1,(const unsigned char*)"Sp",2,sp,i);
        ASSERT(sample.result!=TLFound);
    }
    TLClear(&sample);
    TLAdd(&sample,1,(const unsigned char*)"U",1,0,0);
    ASSERT(sample.result==TLInvalid);
    TLClear(&sample);
    const unsigned char embedded[]={4,'x','.',0,'a'};
    TLAdd(&sample,1,(const unsigned char*)"U",1,embedded,sizeof(embedded));
    ASSERT(sample.result==TLInvalid);
    TLClear(&sample);
    char huge[TL_MAX+4];
    memset(huge,'q',sizeof(huge)-1);huge[sizeof(huge)-1]=0;
    uri(huge,4); ASSERT(sample.result==TLInvalid);
    TLClear(&sample);
    uri("alipay.com/a",2);
    ASSERT(!strcmp(sample.url,"https://www.alipay.com/a"));
    printf("%d checks passed. All samples were local fixtures.\n",checks);
    return 0;
}
