import RingsCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var whoop = WhoopClient.shared
    @Environment(\.ringColors) private var colors
    @State private var page = 0

    var body: some View {
        PhoneScreen {
            VStack(alignment: .leading, spacing: 20) {
                TerminalHeader(title: "НАГРУЗКА · ЦИ · ОСОЗНАННОСТЬ")
                    .padding(.top, 12)
                Spacer(minLength: 0)
                switch page {
                case 0: intro
                case 1: health
                default: whoopPage
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { index in
                        Rectangle().fill(index == page ? Phosphor.ph : Phosphor.dim).frame(width: 18, height: 4)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(20)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 18) {
            RingsView(strain: 68, energy: 80, mind: 45)
                .frame(width: 200, height: 200)
                .frame(maxWidth: .infinity)
            Perk(.hello, size: 110).frame(maxWidth: .infinity)
            legend(colors.strain, "НАГРУЗКА", "пульсовые зоны З1–З5 и нагрузка WHOOP")
            legend(colors.energy, "ЦИ", "ВСР, сон, пульс и дыхание по «Су вэнь», практика")
            legend(colors.mind, "ОСОЗНАННОСТЬ", "минуты медитации, дыхания, цигун")
            Note(text: "Кольца — ориентир для регулярной практики и заботы о теле. Это не мера духовного прогресса и не соревнование: дни отдыха — тоже часть пути.")
            PillButton(title: "ДАЛЕЕ", color: Phosphor.ph, filled: true) { page = 1 }
                .environment(\.ringScale, 1.3)
        }
    }

    private var health: some View {
        VStack(alignment: .leading, spacing: 16) {
            Perk(.health, size: 130).frame(maxWidth: .infinity)
            Text("APPLE HEALTH").font(RingsFont.display(18)).tracking(3)
            Note(text: "Чтобы считать кольца, приложению нужно читать: пульс, вариабельность пульса, пульс покоя, шаги, частоту дыхания, сон, тренировки и сессии осознанности. Записывает оно только ваши практики.")
            Note(text: "Данные Здоровья обрабатываются на iPhone и Apple Watch и никуда не отправляются.")
            PillButton(title: "РАЗРЕШИТЬ ДОСТУП", color: Phosphor.ph, filled: true) {
                Task {
                    await model.requestHealthAccess()
                    page = 2
                }
            }
            .environment(\.ringScale, 1.3)
        }
    }

    private var whoopPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("WHOOP").font(RingsFont.display(18)).tracking(3)
            Note(text: "Если носите WHOOP — подключите его: нагрузка (Strain) и восстановление (Recovery) будут браться оттуда. Можно сделать позже в настройках.")
            if whoop.connected {
                Text("WHOOP ПОДКЛЮЧЁН ✓").font(RingsFont.mono(15)).glow(Phosphor.ph)
            } else {
                PillButton(title: whoop.busy ? "ПОДКЛЮЧАЮ…" : "ПОДКЛЮЧИТЬ WHOOP", color: Phosphor.ph, filled: false) {
                    Task { await model.connectWhoop() }
                }
                .environment(\.ringScale, 1.3)
            }
            PillButton(title: whoop.connected ? "ГОТОВО" : "ПОЗЖЕ", color: Phosphor.ph, filled: true) {
                Task { await model.finishOnboarding() }
            }
            .environment(\.ringScale, 1.3)
        }
    }

    private func legend(_ color: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Rectangle().fill(color).frame(width: 10, height: 10).glow(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(RingsFont.mono(15)).foregroundStyle(color)
                Text(text).font(RingsFont.mono(12)).foregroundStyle(Phosphor.phd)
            }
        }
    }
}
