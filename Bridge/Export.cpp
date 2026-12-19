// Standalone offline exporter. No runtime library or process is needed for playback.
#include "Spine.h"
#include <cmath>
#include <cstdio>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <string>

static FILE *out;
static size_t total;
static void bytes(const void *data, size_t size) {
    total += size;
    if (total > 192*1024*1024 || (size && fwrite(data,1,size,out)!=size))
        throw std::runtime_error("motion too large or write failed");
}
template<class T> static void writeValue(T x) { bytes(&x,sizeof x); }

int main(int argc, char **argv) {
    if (argc!=5) { fprintf(stderr,"usage: arkmates-export atlas skeleton json|binary output\n"); return 2; }
    out = fopen(argv[4],"wb");
    if (!out) return 1;
    try {
        bytes("ARKM0001",8);
        for (int action=0;action<4;action++) {
            std::unique_ptr<AMRig,decltype(&amClose)> rig(amOpen(argv[1],argv[2],!strcmp(argv[3],"binary")),amClose);
            if (!rig) throw std::runtime_error("invalid rig");
            if (!action) {
                for (int page=0;auto file=amTexture(rig.get(),page);page++) {
                    writeValue(int(strlen(file)));
                    bytes(file,strlen(file));
                }
                writeValue(0);
            }
            float duration=amPlay(rig.get(),action,1);
            if (!std::isfinite(duration) || duration<0 || duration>120) throw std::runtime_error("invalid duration");
            if (!duration && !action) duration=1;
            int frames=int(ceil(duration*30));
            writeValue(duration);
            writeValue(frames);
            if (!frames) continue;
            for (int i=0;i<frames;i++) {
                AMFrame f=amStep(rig.get(),i ? duration/frames : 0);
                writeValue(f.count);
                writeValue(f.batchCount);
                bytes(f.vertices,f.count*sizeof(AMVertex));
                bytes(f.batches,f.batchCount*sizeof(AMBatch));
            }
        }
        return fclose(out)!=0;
    } catch (const std::exception& e) {
        fprintf(stderr,"%s\n",e.what());
        fclose(out);
        remove(argv[4]);
        return 1;
    }
}
