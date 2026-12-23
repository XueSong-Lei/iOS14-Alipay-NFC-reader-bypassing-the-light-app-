#pragma once
/* Normalized input from an iOS NFCNDEFPayload. No storage, network, or system calls. */
#define TL_MAX 8192
typedef enum { TLNone, TLFound, TLOtherSite, TLInvalid, TLAmbiguous } TLResult;
typedef struct {
    TLResult result;
    unsigned int records;
    char host[254];
    char url[TL_MAX+1];
} TLReading;
void TLAdd(TLReading *out, unsigned int tnf, const unsigned char *type, unsigned long nt,
           const unsigned char *payload, unsigned long np);
void TLClear(TLReading *out);
