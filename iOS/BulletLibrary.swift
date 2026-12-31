import Foundation

/// A factory bullet from a maker's published data, for filling in a rifle's bullet data.
/// Generated 2026-12-31 from:
///   Berger: 2026 catalog (G1, G7, minimum twist) joined by part number with the 2024 catalog's
///           reference charts (overall length).
///   Hornady: hornady.com/bc, Mach 2.25 G1/G7 (Hornady publishes no bullet lengths).
/// Every value can still be edited after it's filled in.
struct BulletSpec: Identifiable, Hashable {
    let maker: String
    let name: String
    /// Inches.
    let diameter: Double
    /// Grains.
    let weight: Double
    let g1: Double
    let g7: Double?
    /// Overall length, inches (nil = not published).
    let length: Double?
    /// Maker's minimum barrel twist, e.g. "1:8".
    let minTwist: String?

    var id: String { maker + " " + name }

    var caliber: String {
        switch diameter {
        case 0.172: return ".17"
        case 0.204: return ".20"
        case 0.224: return ".22 (.224)"
        case 0.243: return "6mm (.243)"
        case 0.257: return ".25 (.257)"
        case 0.264: return "6.5mm (.264)"
        case 0.277: return ".270 / 6.8mm (.277)"
        case 0.284: return "7mm (.284)"
        case 0.308: return ".30 (.308)"
        case 0.338: return ".338"
        case 0.375: return ".375"
        case 0.416: return ".416"
        default: return String(format: "%.3f", diameter)
        }
    }

    /// BC for a drag model: the published one, or nil if the maker gives none for it.
    func bc(_ model: DragModel) -> Double? { model == .g7 ? g7 : g1 }
}

enum BulletLibrary {
    static func find(_ id: String?) -> BulletSpec? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    /// Diameters in order, for the picker's sections.
    static var diameters: [Double] { Array(Set(all.map(\.diameter))).sorted() }

    private static func b(_ maker: String, _ name: String, _ d: Double, _ w: Double, _ g1: Double, _ g7: Double?,
                          _ len: Double?, _ twist: String?) -> BulletSpec {
        BulletSpec(maker: maker, name: name, diameter: d, weight: w, g1: g1, g7: g7, length: len, minTwist: twist)
    }

    static let all: [BulletSpec] = [
        b("Berger", "22 Cal 85.5 gr Long Range Hybrid Target", 0.224, 85.5, 0.524, 0.268, 1.167, "1:8"),
        b("Berger", "6mm 109 gr Long Range Hybrid Target", 0.243, 109, 0.568, 0.292, 1.277, "1:8"),
        b("Berger", "25 Cal 135 gr Long Range Hybrid Target", 0.257, 135, 0.650, 0.334, 1.416, "1:8"),
        b("Berger", "6.5mm 144 gr Long Range Hybrid Target", 0.264, 144, 0.655, 0.336, 1.413, "1:8"),
        b("Berger", "6.5mm 153.5 gr Long Range Hybrid Target", 0.264, 153.5, 0.694, 0.356, 1.514, "1:8"),
        b("Berger", "7mm 190 gr Long Range Hybrid Target", 0.284, 190, 0.751, 0.384, 1.601, "1:9"),
        b("Berger", "30 Cal 208 gr Long Range Hybrid Target", 0.308, 208, 0.689, 0.354, 1.575, "1:10"),
        b("Berger", "30 Cal 220 gr Long Range Hybrid Target", 0.308, 220, 0.717, 0.369, 1.597, "1:10"),
        b("Berger", "30 Cal 245 gr Long Range Hybrid Target", 0.308, 245, 0.846, 0.433, 1.775, "1:9"),
        b("Berger", "22 Cal 70 gr VLD Target", 0.224, 70, 0.374, 0.191, 0.961, "1:9"),
        b("Berger", "22 Cal 75 gr VLD Target", 0.224, 75, 0.421, 0.216, 1.051, "1:8"),
        b("Berger", "22 Cal 80 gr VLD Target", 0.224, 80, 0.455, 0.233, 1.106, "1:8"),
        b("Berger", "22 Cal 90 gr VLD Target", 0.224, 90, 0.534, 0.274, 1.254, "1:7"),
        b("Berger", "6mm 95 gr VLD Target", 0.243, 95, 0.467, 0.240, 1.130, "1:9"),
        b("Berger", "6mm 105 gr VLD Target", 0.243, 105, 0.517, 0.265, 1.222, "1:8"),
        b("Berger", "6mm 115 gr VLD Target", 0.243, 115, 0.563, 0.289, 1.332, "1:7"),
        b("Berger", "6.5mm 130 gr VLD Target", 0.264, 130, 0.562, 0.288, 1.310, "1:8"),
        b("Berger", "6.5mm 140 gr VLD Target", 0.264, 140, 0.593, 0.304, 1.387, "1:8"),
        b("Berger", "7mm 168 gr VLD Target", 0.284, 168, 0.628, 0.322, 1.431, "1:10"),
        b("Berger", "7mm 180 gr VLD Target", 0.284, 180, 0.683, 0.350, 1.520, "1:9"),
        b("Berger", "30 Cal 168 gr VLD Target", 0.308, 168, 0.507, 0.260, 1.251, "1:13"),
        b("Berger", "30 Cal 185 gr VLD Target", 0.308, 185, 0.543, 0.278, 1.383, "1:12"),
        b("Berger", "30 Cal 210 gr VLD Target", 0.308, 210, 0.621, 0.318, 1.460, "1:11"),
        b("Berger", "375 Cal 379 gr ELR Match Solid", 0.375, 379, 0.951, 0.487, 2.236, "1:8"),
        b("Berger", "375 Cal 407 gr ELR Match Solid", 0.375, 407, 1.022, 0.523, 2.347, "1:8"),
        b("Berger", "6mm 105 gr Hybrid Target", 0.243, 105, 0.536, 0.275, 1.256, "1:8"),
        b("Berger", "6.5mm 140 gr Hybrid Target", 0.264, 140, 0.607, 0.311, 1.407, "1:8"),
        b("Berger", "6.8mm / 270 Cal 150 gr Hybrid Target", 0.277, 150, 0.566, 0.282, nil, "1:10"),
        b("Berger", "7mm 180 gr Hybrid Target", 0.284, 180, 0.680, 0.349, 1.527, "1:9"),
        b("Berger", "7mm 184 gr F-Open Hybrid Target", 0.284, 184, 0.695, 0.356, 1.575, "1:9"),
        b("Berger", "30 Cal 155 gr Hybrid Target", 0.308, 155, 0.478, 0.245, 1.271, "1:12"),
        b("Berger", "30 Cal 168 gr Hybrid Target", 0.308, 168, 0.515, 0.264, 1.287, "1:12"),
        b("Berger", "30 Cal 185 gr Hybrid Target", 0.308, 185, 0.576, 0.295, 1.418, "1:11"),
        b("Berger", "30 Cal 200 gr Hybrid Target", 0.308, 200, 0.616, 0.316, 1.489, "1:11"),
        b("Berger", "30 Cal 200 gr .20X Hybrid Target", 0.308, 200, 0.640, 0.328, 1.508, "1:11"),
        b("Berger", "30 Cal 215 gr Hybrid Target", 0.308, 215, 0.691, 0.354, 1.598, "1:10"),
        b("Berger", "30 Cal 230 gr Hybrid Target", 0.308, 230, 0.717, 0.368, 1.668, "1:10"),
        b("Berger", "375 Cal 410 gr Hybrid Target", 0.375, 410, 0.928, 0.475, 2.037, "1:11.5"),
        b("Berger", "22 Cal 77 gr OTM Tactical", 0.224, 77, 0.374, 0.192, 1.015, "1:8"),
        b("Berger", "6.5mm 130 gr AR Hybrid OTM Tactical", 0.264, 130, 0.560, 0.287, 1.295, "1:10"),
        b("Berger", "30 Cal 175 gr OTM Tactical", 0.308, 175, 0.512, 0.263, 1.261, "1:13"),
        b("Berger", "30 Cal 185 gr Juggernaut OTM Tactical", 0.308, 185, 0.552, 0.283, 1.355, "1:12"),
        b("Berger", "30 Cal 230 gr Hybrid OTM Tactical", 0.308, 230, 0.710, 0.364, 1.608, "1:10"),
        b("Berger", "338 Cal 250 gr Hybrid OTM Tactical", 0.338, 250, 0.682, 0.349, 1.635, "1:12"),
        b("Berger", "338 Cal 300 gr Hybrid OTM Tactical", 0.338, 300, 0.822, 0.421, 1.819, "1:10"),
        b("Berger", "22 Cal 52 gr FB Target", 0.224, 52, 0.235, nil, 0.714, "1:14"),
        b("Berger", "22 Cal 55 gr FB Target", 0.224, 55, 0.254, nil, 0.749, "1:14"),
        b("Berger", "22 Cal 69 gr BT Target", 0.224, 69, 0.337, 0.167, nil, "1:9"),
        b("Berger", "22 Cal 73 gr BT Target", 0.224, 73, 0.348, 0.178, 0.963, "1:9"),
        b("Berger", "22 Cal 80.5 gr FULLBORE Target", 0.224, 80.5, 0.441, 0.226, 1.091, "1:8"),
        b("Berger", "6mm 65 gr BT Target", 0.243, 65, 0.281, 0.144, 0.833, "1:13"),
        b("Berger", "6mm 68 gr FB Target", 0.243, 68, 0.255, nil, 0.833, "1:13"),
        b("Berger", "6mm 90 gr BT Target", 0.243, 90, 0.409, 0.210, 1.050, "1:10"),
        b("Berger", "6mm 105 gr BT Target", 0.243, 105, 0.494, 0.253, 1.189, "1:8"),
        b("Berger", "6mm 108 gr BT Target", 0.243, 108, 0.522, 0.268, 1.217, "1:8"),
        b("Berger", "6.5mm 120 gr BT Target", 0.264, 120, 0.468, 0.240, 1.219, "1:9"),
        b("Berger", "6.5mm 140 gr LR BT Target", 0.264, 140, 0.593, 0.304, 1.397, "1:8"),
        b("Berger", "30 Cal 115 gr FB Target", 0.308, 115, 0.289, nil, 0.940, "1:19"),
        b("Berger", "30 Cal 150 gr FB Target", 0.308, 150, 0.393, nil, 1.155, "1:15"),
        b("Berger", "30 Cal 155.5 gr FULLBORE", 0.308, 155.5, 0.473, 0.242, 1.226, "1:13"),
        b("Berger", "30 Cal 175 gr Long Range BT", 0.308, 175, 0.512, 0.262, 1.314, "1:13"),
        b("Berger", "30 Cal 185 gr Juggernaut Target", 0.308, 185, 0.555, 0.284, 1.344, "1:12"),
        b("Berger", "6mm 108 gr Elite Hunter", 0.243, 108, 0.559, 0.287, 1.260, "1:8"),
        b("Berger", "25 Cal 133 gr Elite Hunter", 0.257, 133, 0.613, 0.315, 1.407, "1:8"),
        b("Berger", "6.5mm 140 gr Elite Hunter", 0.264, 140, 0.606, 0.310, 1.403, "1:8"),
        b("Berger", "6.5mm 156 gr Elite Hunter", 0.264, 156, 0.679, 0.347, 1.512, "1:8"),
        b("Berger", "270 Cal 170 gr Elite Hunter", 0.277, 170, 0.662, 0.339, 1.490, "1:9"),
        b("Berger", "7mm 175 gr Elite Hunter", 0.284, 175, 0.656, 0.336, 1.502, "1:10"),
        b("Berger", "7mm 195 gr Elite Hunter", 0.284, 195, 0.755, 0.387, 1.648, "1:9"),
        b("Berger", "30 Cal 180 gr Elite Hunter", 0.308, 180, 0.576, 0.295, 1.375, "1:12"),
        b("Berger", "30 Cal 205 gr Elite Hunter", 0.308, 205, 0.631, 0.324, 1.487, "1:11"),
        b("Berger", "30 Cal 217 gr Elite Hunter", 0.308, 217, 0.702, 0.347, nil, "1:10"),
        b("Berger", "30 Cal 245 gr Elite Hunter", 0.308, 245, 0.807, 0.413, 1.775, "1:9"),
        b("Berger", "338 Cal 250 gr Elite Hunter", 0.338, 250, 0.685, 0.351, 1.627, "1:12"),
        b("Berger", "338 Cal 300 gr Elite Hunter", 0.338, 300, 0.814, 0.417, 1.816, "1:10"),
        b("Berger", "6mm 95 gr Classic Hybrid Hunter", 0.243, 95, 0.434, 0.223, 1.069, "1:10"),
        b("Berger", "6.5mm 135 gr Classic Hybrid Hunter", 0.264, 135, 0.584, 0.303, 1.325, "1:8"),
        b("Berger", "270 Cal 130 gr Classic Hybrid Hunter", 0.277, 130, 0.490, 0.251, 1.210, "1:10"),
        b("Berger", "270 Cal 140 gr Classic Hybrid Hunter", 0.277, 140, 0.528, 0.271, 1.274, "1:10"),
        b("Berger", "7mm 150 gr Classic Hybrid Hunter", 0.284, 150, 0.505, 0.258, 1.253, "1:11"),
        b("Berger", "7mm 168 gr Classic Hybrid Hunter", 0.284, 168, 0.566, 0.290, 1.372, "1:10"),
        b("Berger", "30 Cal 168 gr Classic Hybrid Hunter", 0.308, 168, 0.489, 0.251, 1.228, "1:13"),
        b("Berger", "30 Cal 185 gr Classic Hybrid Hunter", 0.308, 185, 0.533, 0.273, 1.314, "1:12"),
        b("Berger", "6mm 87 gr VLD Hunting", 0.243, 87, 0.427, 0.219, 1.042, "1:10"),
        b("Berger", "6mm 95 gr VLD Hunting", 0.243, 95, 0.467, 0.239, 1.130, "1:9"),
        b("Berger", "6mm 105 gr VLD Hunting", 0.243, 105, 0.545, 0.278, 1.223, "1:8"),
        b("Berger", "6mm 115 gr VLD Hunting", 0.243, 115, 0.568, 0.291, 1.348, "1:7"),
        b("Berger", "25 Cal 115 gr VLD Hunting", 0.257, 115, 0.483, 0.247, 1.188, "1:10"),
        b("Berger", "6.5mm 130 gr VLD Hunting", 0.264, 130, 0.562, 0.288, 1.324, "1:8"),
        b("Berger", "6.5mm 140 gr VLD Hunting", 0.264, 140, 0.600, 0.307, 1.390, "1:8"),
        b("Berger", "270 Cal 130 gr VLD Hunting", 0.277, 130, 0.462, 0.236, 1.173, "1:11"),
        b("Berger", "270 Cal 140 gr VLD Hunting", 0.277, 140, 0.504, 0.258, 1.253, "1:11"),
        b("Berger", "270 Cal 150 gr VLD Hunting", 0.277, 150, 0.518, 0.265, 1.294, "1:10"),
        b("Berger", "7mm 140 gr VLD Hunting", 0.284, 140, 0.500, 0.256, 1.267, "1:11"),
        b("Berger", "7mm 168 gr VLD Hunting", 0.284, 168, 0.618, 0.316, 1.433, "1:10"),
        b("Berger", "7mm 180 gr VLD Hunting", 0.284, 180, 0.673, 0.345, 1.506, "1:9"),
        b("Berger", "30 Cal 155 gr VLD Hunting", 0.308, 155, 0.464, 0.238, 1.223, "1:14"),
        b("Berger", "30 Cal 168 gr VLD Hunting", 0.308, 168, 0.498, 0.255, 1.261, "1:13"),
        b("Berger", "30 Cal 175 gr VLD Hunting", 0.308, 175, 0.518, 0.265, 1.328, "1:13"),
        b("Berger", "30 Cal 185 gr VLD Hunting", 0.308, 185, 0.558, 0.286, 1.366, "1:12"),
        b("Berger", "30 Cal 190 gr VLD Hunting", 0.308, 190, 0.566, 0.290, 1.371, "1:12"),
        b("Berger", "30 Cal 210 gr VLD Hunting", 0.308, 210, 0.625, 0.320, 1.470, "1:11"),
        b("Berger", "17 Cal 25 gr FB Varmint", 0.172, 25, 0.152, nil, 0.565, "1:10"),
        b("Berger", "20 Cal 35 gr FB Varmint", 0.204, 35, 0.179, nil, 0.596, "1:14"),
        b("Berger", "20 Cal 40 gr BT Varmint", 0.204, 40, 0.227, 0.116, 0.680, "1:12"),
        b("Berger", "22 Cal 40 gr FB Varmint", 0.224, 40, 0.151, nil, 0.609, "1:15"),
        b("Berger", "22 Cal 52 gr FB Varmint", 0.224, 52, 0.201, nil, 0.717, "1:14"),
        b("Berger", "22 Cal 55 gr FB Varmint", 0.224, 55, 0.209, nil, 0.753, "1:14"),
        b("Berger", "22 Cal 60 gr FB Varmint", 0.224, 60, 0.271, nil, 0.810, "1:12"),
        b("Berger", "6mm 80 gr FB Varmint", 0.243, 80, 0.300, nil, 0.913, "1:12"),
        b("Berger", "6mm 88 gr High BC FB Varmint", 0.243, 88, 0.380, nil, 1.059, "1:10"),
        b("Hornady", "22 Cal 73 gr ELD Match", 0.224, 73, 0.398, 0.200, nil, nil),
        b("Hornady", "22 Cal 75 gr ELD Match", 0.224, 75, 0.467, 0.235, nil, nil),
        b("Hornady", "22 Cal 80 gr ELD Match", 0.224, 80, 0.485, 0.244, nil, nil),
        b("Hornady", "22 Cal 88 gr ELD Match", 0.224, 88, 0.545, 0.274, nil, nil),
        b("Hornady", "6mm 108 gr ELD Match", 0.243, 108, 0.536, 0.270, nil, nil),
        b("Hornady", "25 Cal 134 gr ELD Match", 0.257, 134, 0.645, 0.325, nil, nil),
        b("Hornady", "6.5mm 100 gr ELD Match", 0.264, 100, 0.385, 0.194, nil, nil),
        b("Hornady", "6.5mm 120 gr ELD Match", 0.264, 120, 0.486, 0.245, nil, nil),
        b("Hornady", "6.5mm 123 gr ELD Match", 0.264, 123, 0.506, 0.255, nil, nil),
        b("Hornady", "6.5mm 130 gr ELD Match", 0.264, 130, 0.554, 0.279, nil, nil),
        b("Hornady", "6.5mm 140 gr ELD Match", 0.264, 140, 0.646, 0.326, nil, nil),
        b("Hornady", "6.5mm 147 gr ELD Match", 0.264, 147, 0.697, 0.351, nil, nil),
        b("Hornady", "7mm 162 gr ELD Match", 0.284, 162, 0.670, 0.338, nil, nil),
        b("Hornady", "7mm 180 gr ELD Match (1:8.75 twist)", 0.284, 180, 0.777, 0.391, nil, nil),
        b("Hornady", "7mm 180 gr ELD Match (1:7.5 twist)", 0.284, 180, 0.816, 0.411, nil, nil),
        b("Hornady", "30 Cal 155 gr ELD Match", 0.308, 155, 0.461, 0.232, nil, nil),
        b("Hornady", "30 Cal 168 gr ELD Match", 0.308, 168, 0.523, 0.263, nil, nil),
        b("Hornady", "30 Cal 178 gr ELD Match", 0.308, 178, 0.547, 0.275, nil, nil),
        b("Hornady", "30 Cal 195 gr ELD Match", 0.308, 195, 0.584, 0.294, nil, nil),
        b("Hornady", "30 Cal 208 gr ELD Match", 0.308, 208, 0.690, 0.348, nil, nil),
        b("Hornady", "30 Cal 225 gr ELD Match (1:10 twist)", 0.308, 225, 0.777, 0.391, nil, nil),
        b("Hornady", "30 Cal 225 gr ELD Match (1:7 twist)", 0.308, 225, 0.798, 0.402, nil, nil),
        b("Hornady", "338 Cal 285 gr ELD Match", 0.338, 285, 0.829, 0.417, nil, nil),
        b("Hornady", "22 Cal 76 gr A-Tip Match", 0.224, 76, 0.413, 0.208, nil, nil),
        b("Hornady", "22 Cal 90 gr A-Tip Match", 0.224, 90, 0.585, 0.295, nil, nil),
        b("Hornady", "6mm 110 gr A-Tip Match", 0.243, 110, 0.604, 0.304, nil, nil),
        b("Hornady", "6mm 120 gr A-Tip Match", 0.243, 120, 0.675, 0.340, nil, nil),
        b("Hornady", "6.5mm 135 gr A-Tip Match", 0.264, 135, 0.637, 0.321, nil, nil),
        b("Hornady", "6.5mm 153 gr A-Tip Match", 0.264, 153, 0.704, 0.355, nil, nil),
        b("Hornady", "7mm 166 gr A-Tip Match", 0.284, 166, 0.664, 0.332, nil, nil),
        b("Hornady", "7mm 190 gr A-Tip Match", 0.284, 190, 0.838, 0.422, nil, nil),
        b("Hornady", "30 Cal 176 gr A-Tip Match", 0.308, 176, 0.564, 0.284, nil, nil),
        b("Hornady", "30 Cal 177 gr A-Tip Match", 0.308, 177, 0.565, 0.285, nil, nil),
        b("Hornady", "30 Cal 230 gr A-Tip Match", 0.308, 230, 0.823, 0.414, nil, nil),
        b("Hornady", "30 Cal 250 gr A-Tip Match", 0.308, 250, 0.878, 0.442, nil, nil),
        b("Hornady", "338 Cal 300 gr A-Tip Match", 0.338, 300, 0.863, 0.435, nil, nil),
        b("Hornady", "375 Cal 390 gr A-Tip Match", 0.375, 390, 0.987, 0.497, nil, nil),
        b("Hornady", "416 Cal 500 gr A-Tip Match", 0.416, 500, 0.976, 0.493, nil, nil),
        b("Hornady", "6mm 90 gr ELD-X", 0.243, 90, 0.410, 0.206, nil, nil),
        b("Hornady", "6mm 103 gr ELD-X", 0.243, 103, 0.512, 0.258, nil, nil),
        b("Hornady", "25 Cal 110 gr ELD-X", 0.257, 110, 0.465, 0.234, nil, nil),
        b("Hornady", "6.5mm 143 gr ELD-X", 0.264, 143, 0.623, 0.314, nil, nil),
        b("Hornady", "270 Cal 145 gr ELD-X", 0.277, 145, 0.536, 0.270, nil, nil),
        b("Hornady", "7mm 150 gr ELD-X", 0.284, 150, 0.574, 0.289, nil, nil),
        b("Hornady", "7mm 162 gr ELD-X", 0.284, 162, 0.631, 0.318, nil, nil),
        b("Hornady", "7mm 175 gr ELD-X", 0.284, 175, 0.689, 0.347, nil, nil),
        b("Hornady", "30 Cal 178 gr ELD-X", 0.308, 178, 0.552, 0.278, nil, nil),
        b("Hornady", "30 Cal 200 gr ELD-X", 0.308, 200, 0.597, 0.301, nil, nil),
        b("Hornady", "30 Cal 212 gr ELD-X (1:10 twist)", 0.308, 212, 0.663, 0.334, nil, nil),
        b("Hornady", "30 Cal 212 gr ELD-X (1:7 twist)", 0.308, 212, 0.702, 0.354, nil, nil),
        b("Hornady", "30 Cal 220 gr ELD-X", 0.308, 220, 0.654, 0.329, nil, nil),
        b("Hornady", "338 Cal 230 gr ELD-X", 0.338, 230, 0.616, 0.310, nil, nil),
        b("Hornady", "338 Cal 270 gr ELD-X", 0.338, 270, 0.757, 0.381, nil, nil),
        b("Hornady", "22 Cal 62 gr ELD-VT", 0.224, 62, 0.395, 0.199, nil, nil),
        b("Hornady", "6mm 80 gr ELD-VT", 0.243, 80, 0.410, 0.206, nil, nil),
        b("Hornady", "6.5mm 100 gr ELD-VT", 0.264, 100, 0.448, 0.226, nil, nil),
        b("Hornady", "30 Cal 174 gr ELD-VT", 0.308, 174, 0.573, 0.289, nil, nil),
    ]
}
