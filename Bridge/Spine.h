#pragma once
#ifdef __cplusplus
extern "C" {
#endif
typedef struct AMRig AMRig;
typedef struct { float x,y,u,v,r,g,b,a; } AMVertex;
typedef struct { int page,blend,first,count; } AMBatch;
typedef struct { const AMVertex *vertices; int count; const AMBatch *batches; int batchCount; } AMFrame;
AMRig *amOpen(const char *atlas, const char *skeleton, int binary);
void amClose(AMRig *rig);
const char *amTexture(AMRig *rig, int index);
float amPlay(AMRig *rig, int action, int loop);
AMFrame amStep(AMRig *rig, float seconds);
#ifdef __cplusplus
}
#endif
