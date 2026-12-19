#include "Spine.h"
#include <spine/spine.h>
#include <algorithm>
#include <cctype>
#include <memory>
#include <string>
#include <vector>
using namespace spine;

SpineExtension *spine::getDefaultExtension() { return new DefaultSpineExtension(); }

struct AMRig {
    std::unique_ptr<Atlas> atlas;
    std::unique_ptr<SkeletonData> data;
    std::unique_ptr<Skeleton> skeleton;
    std::unique_ptr<AnimationStateData> mixes;
    std::unique_ptr<AnimationState> state;
    SkeletonClipping clip;
    Vector<float> positions;
    std::vector<AMVertex> vertices;
    std::vector<AMBatch> batches;
    Animation *motions[4] = {};

    Animation *find(std::initializer_list<const char *> names) {
        auto &animations = data->getAnimations();
        for (bool partial : {false, true}) for (auto name : names) {
            for (size_t i=0; i<animations.size(); ++i) {
                std::string key = animations[i]->getName().buffer();
                for (char &c : key) c = std::tolower((unsigned char)c);
                if (partial ? key.find(name)!=std::string::npos : key==name) return animations[i];
            }
        }
        return nullptr;
    }

    void append(Slot &slot, Attachment *attachment) {
        unsigned short quad[] = {0,1,2,2,3,0};
        unsigned short *indices = quad;
        size_t length = 6;
        float *uv = nullptr;
        Color *tint = nullptr;
        AtlasRegion *region = nullptr;
        if (attachment->getRTTI().isExactly(RegionAttachment::rtti)) {
            auto *part = static_cast<RegionAttachment *>(attachment);
            positions.setSize(8,0);
            part->computeWorldVertices(slot.getBone(),positions,0);
            uv = part->getUVs().buffer();
            tint = &part->getColor();
            region = static_cast<AtlasRegion *>(part->getRendererObject());
        } else if (attachment->getRTTI().isExactly(MeshAttachment::rtti)) {
            auto *part = static_cast<MeshAttachment *>(attachment);
            positions.setSize(part->getWorldVerticesLength(),0);
            part->computeWorldVertices(slot,positions);
            uv = part->getUVs().buffer();
            tint = &part->getColor();
            indices = part->getTriangles().buffer();
            length = part->getTriangles().size();
            region = static_cast<AtlasRegion *>(part->getRendererObject());
        } else return;
        if (!region || !length || tint->a <= 0) return;
        auto &pages = atlas->getPages();
        size_t page = 0;
        while (page < pages.size() && pages[page]!=region->page) ++page;
        if (page == pages.size()) return;
        auto *xy = positions.buffer();
        if (clip.isClipping()) {
            clip.clipTriangles(xy,indices,length,uv,2);
            indices = clip.getClippedTriangles().buffer();
            length = clip.getClippedTriangles().size();
            xy = clip.getClippedVertices().buffer();
            uv = clip.getClippedUVs().buffer();
        }
        if (!length) return;
        int blend = slot.getData().getBlendMode();
        if (batches.empty() || batches.back().page!=page || batches.back().blend!=blend)
            batches.push_back({int(page),blend,int(vertices.size()),0});
        batches.back().count += int(length);
        auto &c = slot.getColor();
        for (size_t i=0;i<length;++i) {
            int k = 2*indices[i];
            vertices.push_back({xy[k],xy[k+1],uv[k],uv[k+1],
                tint->r*c.r,tint->g*c.g,tint->b*c.b,tint->a*c.a});
        }
    }
};

AMRig *amOpen(const char *atlasPath, const char *path, int binary) {
    auto rig = std::make_unique<AMRig>();
    rig->atlas.reset(new Atlas(atlasPath,nullptr,false));
    if (!rig->atlas->getPages().size()) return nullptr;
    if (binary) {
        SkeletonBinary reader(rig->atlas.get());
        rig->data.reset(reader.readSkeletonDataFile(path));
    } else {
        SkeletonJson reader(rig->atlas.get());
        rig->data.reset(reader.readSkeletonDataFile(path));
    }
    if (!rig->data || !rig->data->getAnimations().size()) return nullptr;
    rig->skeleton.reset(new Skeleton(rig->data.get()));
    rig->mixes.reset(new AnimationStateData(rig->data.get()));
    rig->mixes->setDefaultMix(0.12f);
    rig->state.reset(new AnimationState(rig->mixes.get()));
    rig->motions[0] = rig->find({"relax","idle","default","stand"});
    if (!rig->motions[0]) rig->motions[0] = rig->data->getAnimations()[0];
    rig->motions[1] = rig->find({"move","walk","run"});
    rig->motions[2] = rig->find({"interact","special","attack","skill"});
    rig->motions[3] = rig->find({"special"});
    amPlay(rig.get(),0,1);
    return rig.release();
}

void amClose(AMRig *rig) { delete rig; }
const char *amTexture(AMRig *rig, int index) {
    auto &pages = rig->atlas->getPages();
    return size_t(index)<pages.size() ? pages[index]->name.buffer() : nullptr;
}
float amPlay(AMRig *rig,int action,int loop) {
    if (action<0 || action>3 || !rig->motions[action]) return 0;
    auto *animation = rig->motions[action];
    rig->state->setAnimation(0,animation,loop!=0);
    return animation->getDuration();
}
AMFrame amStep(AMRig *rig, float seconds) {
    auto &s = *rig->skeleton;
    rig->state->update(seconds);
    rig->state->apply(s);
    s.updateWorldTransform();
    rig->vertices.clear();
    rig->batches.clear();
    auto &order = s.getDrawOrder();
    for (size_t i=0; i<order.size(); ++i) {
        auto &slot = *order[i];
        auto *part = slot.getAttachment();
        if (part && slot.getBone().isActive() && slot.getColor().a>0) {
            if (part->getRTTI().isExactly(ClippingAttachment::rtti)) {
                rig->clip.clipStart(slot,static_cast<ClippingAttachment *>(part));
                continue;
            }
            rig->append(slot,part);
        }
        rig->clip.clipEnd(slot);
    }
    rig->clip.clipEnd();
    return {rig->vertices.data(),int(rig->vertices.size()),rig->batches.data(),int(rig->batches.size())};
}
