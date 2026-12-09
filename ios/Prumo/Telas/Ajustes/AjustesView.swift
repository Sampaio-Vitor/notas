import SwiftUI
import UIKit

/// Ajustes (app.js: viewAjustes), numa folha aberta pelo avatar do Hoje: conta e servidor,
/// seções, abas, repetições, lembretes de reunião, backup e sair.
struct AjustesView: View {
    @Environment(Loja.self) private var loja
    @Environment(Rotas.self) private var rotas
    @Environment(\.dismiss) private var fechar
    @Environment(\.scenePhase) private var fase

    @State private var modo: EditMode = .inactive
    @State private var editando: SecaoAberta?
    @State private var excluindo: SecaoAberta?
    @AppStorage(Lembretes.chave) private var lembretes = false
    @AppStorage(AvisosCasa.chave) private var avisosCasa = false
    @State private var bloqueado = false
    @State private var exportando = false
    @State private var backup: ArquivoBackup?
    @State private var confirmarSaida = false
    @State private var saindo = false

    var body: some View {
        NavigationStack {
            List {
                FaixaStatus()
                conta
                secoes
                abas
                repeticoes
                notificacoes
                dados
                rodape
            }
            .fundoPrumo()
            .environment(\.editMode, $modo)
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { fechar() }.fontWeight(.semibold)
                }
            }
            .navigationDestination(for: PaginaAjustes.self) { pagina in
                switch pagina {
                case .repeticoes: RepeticoesView()
                case .contas: ContasRecorrentesView()
                }
            }
        }
        .overlay(alignment: .bottom) { AvisoView() }
        .sheet(item: $editando) { SecaoSheet(id: $0.id) }
        .sheet(item: $excluindo) { s in
            NavigationStack { ExcluirSecaoView(id: s.id ?? "", aoTerminar: { excluindo = nil }) }
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $backup) { CompartilharView(itens: [$0.url]).ignoresSafeArea() }
        .confirmationDialog(loja.pendentes > 0 ? "Há alterações que ainda não foram enviadas e serão perdidas. Sair mesmo assim?" : "Sair do Prumo neste aparelho?",
                            isPresented: $confirmarSaida, titleVisibility: .visible) {
            Button(loja.pendentes > 0 ? "Sair e perder as alterações" : "Sair", role: .destructive) { sair() }
            Button("Cancelar", role: .cancel) {}
        }
        .task { bloqueado = await Lembretes.bloqueado() }
        .onChange(of: fase) { _, nova in
            if nova == .active { Task { bloqueado = await Lembretes.bloqueado(); await Lembretes.agendar(loja) } }
        }
    }

    // MARK: - Conta

    @ViewBuilder private var conta: some View {
        Section {
            HStack(spacing: 14) {
                if let eu = loja.eu {
                    Avatar(pessoa: eu, tamanho: 44)
                } else {
                    Image(systemName: "person.crop.circle.fill").font(.system(size: 44)).foregroundStyle(Color.secundario)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(loja.eu?.name ?? "Sem sessão").font(.headline)
                    Text(servidor).font(.footnote).foregroundStyle(Color.secundario).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Image(systemName: loja.online ? "checkmark.icloud" : "icloud.slash")
                    .foregroundStyle(loja.online ? Color.secundario : Color.atrasado)
                    .accessibilityLabel(loja.online ? "Sincronizado" : "Sem conexão")
            }
            .padding(.vertical, 4)
            Button(role: .destructive) {
                saindo = true
                Task { await loja.sync(); saindo = false; confirmarSaida = true }
            } label: {
                HStack {
                    Text("Sair").foregroundStyle(Color.atrasado)
                    if saindo { Spacer(); ProgressView() }
                }
            }
            .disabled(saindo)
        } header: {
            Text("Conta")
        } footer: {
            if loja.compartilhado {
                Text("Hoje, Backlog, Notas e Contas são só seus; a Casa é compartilhada com \(outras).")
            }
        }
        .listRowBackground(Color.grupo)
    }

    private var servidor: String {
        let u = loja.servidor
        return (u.host() ?? u.absoluteString) + (u.port.map { ":\($0)" } ?? "")
    }
    private var outras: String {
        let nomes = loja.pessoas.filter { $0.id != loja.eu?.id }.map(\.name)
        guard nomes.count > 1 else { return nomes.first ?? "" }
        return nomes.dropLast().joined(separator: ", ") + " e " + nomes.last!
    }

    private func sair() {
        saindo = true
        Task {
            await loja.sair()
            await Lembretes.agendar(loja)
            saindo = false
            rotas.ajustesAberto = false
        }
    }

    // MARK: - Seções

    @ViewBuilder private var secoes: some View {
        let lista = loja.secoes
        Section {
            ForEach(lista) { s in
                Button { editando = SecaoAberta(id: s.id) } label: {
                    HStack(spacing: 12) {
                        Bolinha(cor: corDaSecao(s.id, em: lista), tamanho: 10)
                        Text(s.name).foregroundStyle(.white)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    if lista.count > 1 {
                        Button("Excluir", role: .destructive) { excluir(s) }
                    }
                }
                .contextMenu {
                    Button("Renomear", systemImage: "pencil") { editando = SecaoAberta(id: s.id) }
                    if lista.count > 1 {
                        Button("Excluir seção", systemImage: "trash", role: .destructive) { excluir(s) }
                    }
                }
            }
            .onMove { origem, destino in
                var ids = lista.map(\.id)
                ids.move(fromOffsets: origem, toOffset: destino)
                loja.ajustesOrdenarSecoes(ids)
            }
            if !modo.isEditing {
                Button { editando = SecaoAberta(id: nil) } label: {
                    Label("Nova seção", systemImage: "plus").foregroundStyle(Color.amarelo)
                }
            }
        } header: {
            HStack {
                Text("Seções")
                Spacer()
                if lista.count > 1 {
                    Button(modo.isEditing ? "OK" : "Reordenar") {
                        withAnimation { modo = modo.isEditing ? .inactive : .active }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.amarelo)
                    .textCase(nil)
                }
            }
        } footer: {
            Text("A ordem aqui é a ordem em Hoje e no Backlog e define a cor de cada seção.")
        }
        .listRowBackground(Color.grupo)
    }

    private func excluir(_ s: Secao) {
        let itens = loja.ajustesItensDaSecao(s.id)
        if itens.tarefas.isEmpty && itens.repeticoes.isEmpty {
            loja.ajustesExcluirSecao(s.id, para: nil)
        } else {
            excluindo = SecaoAberta(id: s.id)
        }
    }

    // MARK: - Abas

    private static let opcionais: [(Aba, String)] = [(.reunioes, "Agenda"), (.backlog, "Backlog"), (.notas, "Notas"), (.compras, "Casa"), (.contas, "Contas")]

    @ViewBuilder private var abas: some View {
        let prefs: [String: Bool] = loja.ler("tabPrefs(state)", [:])
        Section {
            ForEach(Self.opcionais, id: \.0) { aba, rotulo in
                Toggle(isOn: Binding(get: { prefs[aba.rawValue] ?? false },
                                     set: { loja.commit("prefs", "tabs", [aba.rawValue: .b($0)]) })) {
                    Label(rotulo, systemImage: aba.icone)
                }
                .tint(.amarelo)
            }
        } header: {
            Text("Abas")
        } footer: {
            Text("Hoje sempre aparece; Ajustes abre pelo seu nome no topo de Hoje. A Agenda mostra tudo que tem horário; com ela ligada, as reuniões saem do Hoje e ficam só lá.")
        }
        .listRowBackground(Color.grupo)
    }

    // MARK: - Repetições

    @ViewBuilder private var repeticoes: some View {
        let n = loja.lerNumero("live(state, 'repeats').length")
        let contas = loja.lerBool("tabPrefs(state).contas")
        Section("Repetições") {
            NavigationLink(value: PaginaAjustes.repeticoes) {
                LabeledContent("Tarefas que se repetem", value: "\(n)")
            }
            if contas {
                NavigationLink(value: PaginaAjustes.contas) {
                    LabeledContent("Contas recorrentes", value: "\(loja.lerNumero("repeatingBills(state).length"))")
                }
            }
        }
        .listRowBackground(Color.grupo)
    }

    // MARK: - Notificações

    @ViewBuilder private var notificacoes: some View {
        Section {
            Toggle("Lembretes de reunião", isOn: Binding(get: { lembretes && !bloqueado }, set: { ligar($0) }))
                .tint(.amarelo)
                .disabled(bloqueado)
            if bloqueado {
                Button("Abrir os ajustes do sistema") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }
                .foregroundStyle(Color.amarelo)
            } else if lembretes {
                Button("Enviar lembrete de teste") { testar() }.foregroundStyle(Color.amarelo)
            }
            Toggle("Avisos da Casa", isOn: Binding(get: { avisosCasa && !bloqueado }, set: { ligarCasa($0) }))
                .tint(.amarelo)
                .disabled(bloqueado)
            if avisosCasa && !bloqueado {
                Button("Enviar aviso de teste") { testarCasa() }.foregroundStyle(Color.amarelo)
            }
        } header: {
            Text("Notificações")
        } footer: {
            Text("\(bloqueado ? "As notificações do Prumo estão bloqueadas nos ajustes do sistema. " : "")Avisa neste aparelho 10 e 5 minutos antes de cada tarefa marcada como Reunião, inclusive as que se repetem, mesmo sem internet. Os avisos da Casa chegam pelo servidor: o que outra pessoa põe nas Compras e os afazeres para você.")
        }
        .listRowBackground(Color.grupo)
    }

    private func ligar(_ ligado: Bool) {
        Task {
            if ligado {
                guard await Lembretes.pedirPermissao() else {
                    lembretes = false
                    bloqueado = await Lembretes.bloqueado()
                    loja.avisar("Permita notificações para o Prumo nos ajustes do sistema.")
                    return
                }
                lembretes = true
                await Lembretes.agendar(loja)
                let n = await UNUserNotificationCenter.current().pendingNotificationRequests().filter { $0.identifier.hasPrefix(Lembretes.prefixo) }.count
                loja.avisar(n == 0 ? "Lembretes ligados. Nenhuma reunião nos próximos dias." : "Lembretes ligados neste aparelho.")
            } else {
                lembretes = false
                await Lembretes.agendar(loja)
            }
        }
    }

    private func ligarCasa(_ ligado: Bool) {
        Task {
            if ligado {
                guard await Lembretes.pedirPermissao() else {
                    avisosCasa = false
                    bloqueado = await Lembretes.bloqueado()
                    loja.avisar("Permita notificações para o Prumo nos ajustes do sistema.")
                    return
                }
                avisosCasa = true
                AvisosCasa.pedirToken()
                loja.avisar("Avisos da Casa ligados neste aparelho.")
            } else {
                avisosCasa = false
                await AvisosCasa.esquecer(loja)
                UIApplication.shared.unregisterForRemoteNotifications()
            }
        }
    }

    /// O servidor manda um aviso a todos os aparelhos desta pessoa, este incluído.
    private func testarCasa() {
        Task {
            do {
                try await loja.pedir("/api/push/test", corpo: Data("{}".utf8))
                loja.avisar("Aviso enviado. Deve chegar em instantes.")
            } catch {
                loja.avisar((error as? ErroServidor)?.mensagem ?? "Não foi possível enviar o teste.")
            }
        }
    }

    private func testar() {
        let c = UNMutableNotificationContent()
        c.title = "Lembrete de teste"
        c.body = "Começa em 10 min · assim chegam os lembretes de reunião"
        c.sound = .default
        c.userInfo = ["abrir": loja.lerBool("tabPrefs(state).reunioes") ? "prumo://agenda" : "prumo://hoje"]
        let pedido = UNNotificationRequest(identifier: "teste-\(novoId())", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
        Task {
            try? await UNUserNotificationCenter.current().add(pedido)
            loja.avisar("Enviada. Deve chegar em alguns segundos.")
        }
    }

    // MARK: - Dados

    @ViewBuilder private var dados: some View {
        Section {
            Button {
                exportando = true
                Task {
                    do { backup = ArquivoBackup(url: try await loja.exportar()) }
                    catch { loja.avisar(error.localizedDescription) }
                    exportando = false
                }
            } label: {
                HStack {
                    Label("Exportar backup", systemImage: "square.and.arrow.up").foregroundStyle(.white)
                    Spacer()
                    if exportando { ProgressView() }
                }
            }
            .disabled(exportando)
        } header: {
            Text("Dados")
        } footer: {
            Text("Um arquivo JSON com tudo o que está no servidor.")
        }
        .listRowBackground(Color.grupo)
    }

    private var rodape: some View {
        let info = Bundle.main.infoDictionary
        let versao = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return Text("Prumo \(versao) (\(build))")
            .font(.footnote).foregroundStyle(Color.secundario)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
    }
}

private enum PaginaAjustes: Hashable { case repeticoes, contas }

/// A seção aberta numa folha (`nil` = nova).
private struct SecaoAberta: Identifiable {
    var id: String?
}

private struct ArquivoBackup: Identifiable {
    let url: URL
    var id: URL { url }
}

/// A folha de compartilhar do sistema.
private struct CompartilharView: UIViewControllerRepresentable {
    var itens: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: itens, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
