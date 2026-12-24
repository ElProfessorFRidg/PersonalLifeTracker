import Foundation

/// Le tracé des lignes par la carte graphique, avec les mêmes règles que `RetroArtMath.point`.
/// Compilé à l'ouverture d'une rétro : pas de fichier .metal, dont la compilation demande un outil absent de certains Xcode.
enum RetroShader {
    /// Segments par ligne.
    static let segments: Int = 512

    /// Un seul tableau de vecteurs : pas de structure dont l'alignement pourrait différer entre Swift et la carte graphique.
    enum Slot {
        /// largeur, hauteur, pixels par point, horloge
        static let screen: Int = 0
        /// avancée du passage, épaisseur d'avant, épaisseur d'après, épaisseur du trait
        static let progress: Int = 1
        /// bord de la nouvelle couleur, force du doigt, doigt x, doigt y
        static let touch: Int = 2
        static let zoneBefore: Int = 3
        static let zoneAfter: Int = 4
        static let shapeABefore: Int = 5
        static let shapeBBefore: Int = 10
        static let shapeAAfter: Int = 15
        static let shapeBAfter: Int = 20
        static let colorBefore: Int = 25
        static let colorAfter: Int = 30
        static let dataBefore: Int = 35
        static let dataAfter: Int = 41
        static let backBefore: Int = 47
        static let backAfter: Int = 48
        static let count: Int = 49
    }

    /// Tout ce que la carte graphique doit savoir pour une image. `edge` : jusqu'où la nouvelle couleur est descendue, en points.
    static func slots(from before: RetroPlate, to after: RetroPlate, width: Float, height: Float, scale: Float, clock: Float, progress: Float,
                      edge: Float, force: Float, finger: SIMD2<Float>) -> [SIMD4<Float>] {
        var u: [SIMD4<Float>] = Array(repeating: SIMD4<Float>(repeating: 0), count: Slot.count)
        u[Slot.screen] = SIMD4<Float>(width, height, scale, clock)
        u[Slot.progress] = SIMD4<Float>(progress, before.lineWidth, after.lineWidth, after.lineWidth)
        u[Slot.touch] = SIMD4<Float>(edge, force, finger.x, finger.y)
        u[Slot.zoneBefore] = before.zone
        u[Slot.zoneAfter] = after.zone
        for i in 0..<RetroArtMath.groups {
            u[Slot.shapeABefore + i] = before.shapes[i].a
            u[Slot.shapeBBefore + i] = before.shapes[i].b
            u[Slot.shapeAAfter + i] = after.shapes[i].a
            u[Slot.shapeBAfter + i] = after.shapes[i].b
            u[Slot.colorBefore + i] = SIMD4<Float>(before.colors[i], 1)
            u[Slot.colorAfter + i] = SIMD4<Float>(after.colors[i], 1)
        }
        for i in 0..<6 {
            u[Slot.dataBefore + i] = SIMD4<Float>(before.data[i * 4], before.data[i * 4 + 1], before.data[i * 4 + 2], before.data[i * 4 + 3])
            u[Slot.dataAfter + i] = SIMD4<Float>(after.data[i * 4], after.data[i * 4 + 1], after.data[i * 4 + 2], after.data[i * 4 + 3])
        }
        u[Slot.backBefore] = SIMD4<Float>(before.background, 1)
        u[Slot.backAfter] = SIMD4<Float>(after.background, 1)
        return u
    }

    static let source: String = """
    #include <metal_stdlib>
    using namespace metal;

    constant float TAU = 6.2831853;
    constant float SEGMENTS = \(segments).0;

    struct Line { float4 position [[position]]; float3 before; float3 after; float side; float alpha; };
    struct Sheet { float4 position [[position]]; };

    static float value(constant float4 *U, int slot, int i) { return U[slot + i / 4][i % 4]; }
    static float smoothed(float a, float b, float f) { return mix(a, b, f * f * (3.0 - 2.0 * f)); }

    static float2 place(constant float4 *U, int g, float u, float t, float4 a, float4 b, float4 z, int data) {
        float T = U[0].w;
        float W = U[0].x;
        float v = (float(g) + u) / 5.0;
        if (b.w < 0.5) {
            float th = t * TAU, ph = u * TAU + T * b.z * 2.0;
            float am = (a.w - a.z) * 0.5, hh = fabs(b.y);
            if (b.y < 0.0) {
                float x = t * 12.0;
                int i = int(floor(x)) % 12;
                am *= 0.55 + 0.6 * mix(value(U, data, i), value(U, data, (i + 1) % 12), fract(x));
            }
            float r = (a.z + a.w) * 0.5 + am * sin(b.x * th + ph) * (0.72 + 0.28 * cos(b.x * hh * th - ph * 2.0));
            return float2(a.x + cos(th) * r, a.y + sin(th) * r);
        }
        if (b.w < 1.5) {
            float x = -20.0 + (W + 40.0) * t, X = x * a.z;
            float wave = sin(X * 0.0105 + v * 2.6 + T * 0.25) * (0.35 + 0.65 * sin(X * 0.0062 + v * 1.9 + 0.6 - T * 0.18));
            return float2(x, a.x + a.y * wave + (v - 0.5) * a.y * 1.5 * cos(X * 0.0083 - 1.0 + v + T * 0.12));
        }
        if (b.w < 2.5) {
            float n = a.x, cw = (z.z - z.x) / n, x = -10.0 + (W + 20.0) * t;
            float f = clamp((x - z.x) / cw - 0.5, 0.0, n - 1.0);
            int i = min(int(n) - 2, int(floor(f)));
            float y = smoothed(value(U, data, i), value(U, data, i + 1), f - float(i));
            return float2(x, z.w - (z.w - z.y) * y * pow(1.0 - v, 0.85) - (1.0 - v) * 10.0 + sin(x * 0.045 + v * 26.0 + T * 0.6) * 1.5);
        }
        if (b.w < 3.5) {
            float th = t * TAU - 1.5707963, x = t * 24.0;
            int i = int(floor(x)) % 24;
            float f = smoothed(value(U, data, i), value(U, data, (i + 1) % 24), fract(x));
            float r = a.z + (a.w - a.z) * (0.14 * v + 0.86 * f * v) + sin(th * 24.0 + v * 18.0 + T * 0.5) * 1.3;
            return float2(a.x + cos(th) * r, a.y + sin(th) * r);
        }
        if (b.w < 4.5) {
            float x = a.x + a.z * t, p = u * TAU;
            return float2(x, a.y + a.w * 0.5 * sin(x * 0.034 / b.x + p + T * b.z) * (0.74 + 0.26 * cos(x * 0.013 / b.x - p * 2.0 + b.y)));
        }
        float x = -20.0 + (W + 40.0) * t;
        return float2(x, a.x + (u - 0.5) * a.y * 2.4 + a.y * sin(x * 0.012 + b.y * 0.9 + u * 1.4 + T * 0.3));
    }

    /// Du motif d'avant à celui d'après, ligne après ligne ; un groupe absent glisse hors de sa place. Le doigt repousse les lignes.
    static float2 bend(constant float4 *U, int g, float u, float t) {
        float W = U[0].x, H = U[0].y, E = U[1].x;
        float2 r = place(U, g, u, t, U[15 + g], U[20 + g], U[4], 41);
        if (E < 1.0) {
            float e = clamp(E * 1.7 - 0.7 * (t * 0.6 + u * 0.4), 0.0, 1.0);
            e = e < 0.5 ? 4.0 * e * e * e : 1.0 - pow(-2.0 * e + 2.0, 3.0) * 0.5;
            float2 o = place(U, g, u, t, U[5 + g], U[10 + g], U[3], 35);
            if (U[5 + g].x < -800.0) o = r + float2(0.0, H * 0.12);
            if (U[15 + g].x < -800.0) r = o + float2(0.0, -H * 0.12);
            r = mix(o, r, e);
        }
        if (U[2].y > 0.01) {
            float2 d = r - float2(U[2].z, U[2].w);
            float l = length(d) + 0.001;
            r += d / l * exp(-l * l / (W * W * 0.028)) * W * 0.075 * U[2].y;
        }
        return r;
    }

    vertex Line retroLine(uint vid [[vertex_id]], uint iid [[instance_id]], constant float4 *U [[buffer(0)]]) {
        int g = int(iid) / 30;
        float u = float(int(iid) % 30) / 30.0;
        float t = float(int(vid) / 2) / SEGMENTS;
        float side = int(vid) % 2 == 0 ? -1.0 : 1.0;
        float W = U[0].x, H = U[0].y, PX = U[0].z, E = U[1].x;
        float2 p = bend(U, g, u, t);
        float2 n = bend(U, g, u, t + 1.0 / SEGMENTS) - p;
        n = normalize(float2(-n.y, n.x) + 0.000001);
        float w = mix(U[1].y, U[1].z, E) * 0.5 + 0.5 / PX;
        p += n * side * w;
        float alpha = 1.0;
        if (E < 1.0) {
            if (U[5 + g].x < -800.0) alpha = clamp(E * 2.0 - 0.4, 0.0, 1.0);
            if (U[15 + g].x < -800.0) alpha = clamp(1.0 - E * 2.0, 0.0, 1.0);
        } else if (U[15 + g].x < -800.0) {
            alpha = 0.0;
        }
        Line out;
        out.position = float4(p.x / W * 2.0 - 1.0, 1.0 - p.y / H * 2.0, 0.0, 1.0);
        out.before = float3(U[25 + g].x, U[25 + g].y, U[25 + g].z);
        out.after = float3(U[30 + g].x, U[30 + g].y, U[30 + g].z);
        out.side = side * w * PX;
        out.alpha = alpha;
        return out;
    }

    /// La nouvelle couleur descend comme un rouleau : au-dessus du bord, l'encre d'après ; en dessous, celle d'avant.
    fragment float4 retroInk(Line in [[stage_in]], constant float4 *U [[buffer(0)]]) {
        float y = in.position.y / U[0].z;
        float a = clamp(U[1].w * U[0].z * 0.5 + 0.5 - fabs(in.side), 0.0, 1.0) * in.alpha;
        float3 c = y < U[2].x ? in.after : in.before;
        return float4(c.x, c.y, c.z, 1.0) * a;
    }

    vertex Sheet retroSheet(uint vid [[vertex_id]]) {
        Sheet out;
        out.position = float4(vid == 1 ? 3.0 : -1.0, vid == 2 ? 3.0 : -1.0, 0.0, 1.0);
        return out;
    }

    fragment float4 retroPaper(Sheet in [[stage_in]], constant float4 *U [[buffer(0)]]) {
        float4 c = in.position.y / U[0].z < U[2].x ? U[48] : U[47];
        return float4(c.x, c.y, c.z, 1.0);
    }
    """
}
