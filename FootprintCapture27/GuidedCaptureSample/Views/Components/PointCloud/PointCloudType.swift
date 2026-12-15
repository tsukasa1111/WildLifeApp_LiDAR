import SwiftUI

enum PointCloudType: String, CaseIterable {
    case standard = "standard_pointcloud.ply"
    case enhanced = "ultra_high_density_pointcloud.ply"
    case research = "research_grade_pointcloud.ply"
    case traditional = "traditional_pointcloud.ply"

    var displayName: String {
        switch self {
        case .standard:
            return "旧形式: 標準"
        case .enhanced:
            return "写真から再構成した点群"
        case .research:
            return "旧形式: 詳細"
        case .traditional:
            return "旧形式: 従来"
        }
    }

    var description: String {
        switch self {
        case .standard:
            return "過去版で保存した位置・色情報"
        case .enhanced:
            return "PhotogrammetrySessionが出力した点群"
        case .research:
            return "過去版で保存した追加属性付きデータ"
        case .traditional:
            return "過去版で保存した点群"
        }
    }

    var color: Color {
        switch self {
        case .standard:
            return .green
        case .enhanced:
            return .blue
        case .research:
            return .purple
        case .traditional:
            return .orange
        }
    }
}
