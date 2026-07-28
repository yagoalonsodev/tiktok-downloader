//
//  BackendConfig.swift
//  tiktok-download-front
//
//  Created by Yago Alonso on 29/06/2026.
//

import Foundation

enum BackendConfig {
    static let baseURL = URL(string: "https://tiktok-download-five.vercel.app")!

    static var apiBaseURL: URL {
        baseURL
    }
}
