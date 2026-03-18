import SwiftUI
import StoreKit

struct PaywallView: View {
    @StateObject private var subService = SubscriptionService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selectedProduct: Product?
    @State private var isPurchasing = false
    @State private var showError = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {

                    // Header
                    VStack(spacing: 8) {
                        Image(systemName: "star.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.yellow)
                        Text("Unlock SiteSnap Pro")
                            .font(.title2.bold())
                        Text("Your trial has ended. Keep organizing your jobsite photos automatically.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 24)
                    .padding(.horizontal)

                    // Feature list
                    VStack(alignment: .leading, spacing: 14) {
                        FeatureRow(icon: "location.fill", text: "Auto-sort photos by project location")
                        FeatureRow(icon: "calendar", text: "Timeline view grouped by day")
                        FeatureRow(icon: "tag.fill", text: "Tag photos: Before, After, Issue, Completed")
                        FeatureRow(icon: "doc.richtext", text: "Export PDF reports — share instantly")
                        FeatureRow(icon: "photo.stack", text: "Works with your full photo library")
                        Divider()
                        FeatureRow(icon: "folder.badge.gearshape", text: "AI Auto-Group by trade (Electrical, Plumbing…)", badge: "UNLIMITED")
                    }
                    .padding()
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)

                    // Plans
                    if subService.isLoading {
                        ProgressView()
                    } else if subService.products.isEmpty {
                        Text("Could not load plans. Check your connection.")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    } else {
                        VStack(spacing: 12) {
                            ForEach(subService.products, id: \.id) { product in
                                PlanCard(product: product, isSelected: selectedProduct?.id == product.id) {
                                    selectedProduct = product
                                }
                            }
                        }
                        .padding(.horizontal)
                    }

                    // Purchase button
                    Button {
                        guard let product = selectedProduct else { return }
                        Task {
                            isPurchasing = true
                            defer { isPurchasing = false }
                            do {
                                try await subService.purchase(product)
                                dismiss()
                            } catch {
                                showError = true
                            }
                        }
                    } label: {
                        Group {
                            if isPurchasing {
                                ProgressView().tint(.white)
                            } else {
                                Text(selectedProduct == nil ? "Select a Plan" : "Subscribe Now")
                                    .font(.body.bold())
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(selectedProduct == nil ? Color.secondary : Color.blue)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(selectedProduct == nil || isPurchasing)
                    .padding(.horizontal)

                    // Restore
                    Button("Restore Purchases") {
                        Task { await subService.restorePurchases() }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    Text("Subscriptions auto-renew. Cancel anytime in Settings.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.bottom, 32)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Dismiss") { dismiss() }
                        .font(.subheadline)
                }
            }
            .task {
                await subService.loadProducts()
                if let first = subService.products.first {
                    selectedProduct = first
                }
            }
            .alert("Purchase Failed", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(subService.errorMessage ?? "Please try again.")
            }
        }
    }
}

private struct FeatureRow: View {
    let icon: String
    let text: String
    var badge: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.blue)
                .frame(width: 22)
            Text(text)
                .font(.subheadline)
            if let badge {
                Spacer()
                Text(badge)
                    .font(.caption2.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.blue)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
        }
    }
}

private struct PlanCard: View {
    let product: Product
    let isSelected: Bool
    let onTap: () -> Void

    var isYearly: Bool { product.id.contains("yearly") || product.id == "yearlyNoUnlimited" }
    // yearlyNoUnlimited is also unlimited per updated plan structure
    var isUnlimited: Bool { product.id.contains("unlimited") || product.id == "yearlyNoUnlimited" }

    var planName: String {
        switch product.id {
        case "10":                return "Monthly"
        case "unlimited":         return "Monthly Unlimited"
        case "yearlyNoUnlimited": return "Yearly"
        case "yearlyUnlimited":   return "Yearly Unlimited"
        default:                  return product.displayName
        }
    }

    var subtitle: String {
        if isUnlimited {
            return isYearly
                ? "Unlimited photos · AI sorting · Only \(String(format: "%.2f", (product.price as Decimal as NSDecimalNumber).doubleValue / 12))/mo"
                : "Unlimited photos · AI sorting included"
        } else {
            return "Up to 20 photos per project · No AI sorting"
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(planName)
                            .font(.headline)
                        if product.id == "yearlyUnlimited" {
                            Text("BEST VALUE")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.green).foregroundStyle(.white)
                                .clipShape(Capsule())
                        } else if isUnlimited {
                            Text("UNLIMITED")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.blue).foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(product.displayPrice)
                        .font(.title3.bold())
                        .foregroundStyle(.primary)
                    if !isYearly {
                        Text("/mo")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? Color.blue : Color.secondary.opacity(0.3), lineWidth: isSelected ? 2 : 1)
                    .background(.background.opacity(0.001))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isSelected ? Color.blue.opacity(0.06) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }
}
