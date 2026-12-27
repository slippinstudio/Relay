//
//  AboutView.swift
//  Relay
//
//  关于页面
//

import SwiftUI

struct AboutView: View {
    let updateController: ApplicationUpdateController

    /// 从 Bundle 中获取应用版本号
    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let version, let build { return "\(version) (\(build))" }
        return version ?? build ?? AppLocalized("version.unavailable")
    }

    private var copyrightText: String {
        let currentYear = max(2024, Calendar(identifier: .gregorian).component(.year, from: Date()))
        return currentYear > 2024
            ? "Copyright © 2024-\(currentYear) SlippinDylan Studio"
            : "Copyright © 2024 SlippinDylan Studio"
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 10) {
                // 应用图标
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 112, height: 112)

                Text("Relay")
                    .font(.system(size: 30, weight: .bold))

                Text(appVersion)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .frame(height: 22)
                    .background(
                        Color(nsColor: .quaternarySystemFill),
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                    .padding(.bottom, 6)

                Button("检查更新…") {
                    updateController.checkForUpdates()
                }
                .controlSize(.regular)
                .disabled(!updateController.canCheckForUpdates)
            }

            Spacer()

            Text(copyrightText)
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
    }
}

#Preview {
    AboutView(updateController: ApplicationUpdateController(updaterEnabled: false))
}
