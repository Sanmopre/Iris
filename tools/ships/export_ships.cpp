// Writes the ships that the terrain generator draws (spain_tileset_generator, tiler/src/ship_models.cpp) as plain numbers, for
// make_ships.py. Usage: export_ships <out dir> name:design:length:beam:tiers:seed ...
// A file <name>.bin: for every part a line "part <material> <level> <vertices> <indices>\n", then the vertices (position, normal,
// colour, uv: 11 floats) and the indices (uint32). Frame: x to starboard, y to the bow, z up, 0 on the water.
#include <cstdio>
#include <sstream>

#include "industry_pen.hpp"
#include "ships.hpp"

using namespace st;

static void write(FILE* f, const std::string& material, int level, const obj::Part& p) {
    if (p.idx.empty()) return;
    std::fprintf(f, "part %s %d %zu %zu\n", material.c_str(), level, p.pos.size(), p.idx.size());
    for (size_t i = 0; i < p.pos.size(); ++i) {
        const float v[11] = {float(p.pos[i][0]), float(p.pos[i][1]), float(p.pos[i][2]), float(p.nrm[i][0]), float(p.nrm[i][1]), float(p.nrm[i][2]),
                             p.col[i][0], p.col[i][1], p.col[i][2], i < p.uv.size() ? float(p.uv[i][0]) : 0.f, i < p.uv.size() ? float(p.uv[i][1]) : 0.f};
        std::fwrite(v, 4, 11, f);
    }
    std::fwrite(p.idx.data(), 4, p.idx.size(), f);
}

static obj::V3 turn(const std::array<double, 4>& q, const obj::V3& v) {
    const obj::V3 u{q[0], q[1], q[2]}, t = obj::mul(obj::cross(u, v), 2);
    return obj::add(obj::add(v, obj::mul(t, q[3])), obj::cross(u, t));
}

int main(int n, char** a) {
    const auto models = ships::models();
    for (int i = 2; i < n; ++i) {
        std::stringstream in(a[i]);
        std::string f[6];
        for (auto& s : f) std::getline(in, s, ':');
        ships::Ship s;
        s.design = f[1];
        s.length = std::stod(f[2]);
        s.beam = std::stod(f[3]);
        s.tiers = std::stod(f[4]);
        s.group = f[0];
        obj::Mesh far, near, close;
        near.close = &close;
        // the paint comes from a hash of the place: draw it there, then move it back
        s.p = {std::stod(f[5]) * 1000.0, 0};
        ships::emit(far, near, s);
        FILE* out = std::fopen((std::string(a[1]) + "/" + f[0] + ".bin").c_str(), "wb");
        if (!out) return 1;
        const obj::Mesh* all[3] = {&far, &near, &close};
        for (int level = 0; level < 3; ++level) {
            std::map<std::string, obj::Part> parts = all[level]->parts();
            for (auto& [m, p] : parts) for (auto& v : p.pos) v[0] -= s.p[0];
            for (const auto& [k, copies] : all[level]->placed) {
                const auto& model = models.at(size_t(k));
                for (const auto& c : copies) {
                    obj::Part& to = parts[model.material];
                    const uint32_t at = uint32_t(to.pos.size());
                    for (size_t v = 0; v < model.part.pos.size(); ++v) {
                        const auto& q = model.part.pos[v];
                        to.pos.push_back(obj::add(turn(c.q, {q[0] * c.scale[0], q[1] * c.scale[1], q[2] * c.scale[2]}), {c.p[0] - s.p[0], c.p[1], c.p[2]}));
                        to.nrm.push_back(turn(c.q, model.part.nrm[v]));
                        to.col.push_back(model.part.col[v]);
                        to.uv.push_back(v < model.part.uv.size() ? model.part.uv[v] : obj::Pt{0, 0});
                    }
                    for (uint32_t v : model.part.idx) to.idx.push_back(at + v);
                }
            }
            for (const auto& [m, p] : parts) write(out, m, level, p);
        }
        std::fclose(out);
        std::printf("%s far %zu near %zu close %zu\n", f[0].c_str(), far.triangles(), near.triangles(), close.triangles());
    }
}
