import SwiftUI

/// Entrar: quem está entrando e a senha, como no PWA. O aparelho lembra a última pessoa.
/// O endereço do servidor fica escondido em "Servidor", para testes.
struct EntrarView: View {
    @Environment(Loja.self) private var loja
    @State private var pessoas: [Pessoa] = []
    @State private var escolhida: String?
    @State private var senha = ""
    @State private var erro = ""
    @State private var entrando = false
    @State private var endereco = ""
    @State private var mostrarServidor = false
    @FocusState private var focoSenha: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image("Logo").resizable().frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 16))
                        Text("Prumo").font(.system(.largeTitle, design: .rounded).weight(.bold))
                        Text("Tarefas, notas, Casa e contas.").font(.subheadline).foregroundStyle(Color.secundario)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }
                if pessoas.count > 1 {
                    Section("Quem está entrando?") {
                        HStack(spacing: 10) {
                            ForEach(pessoas) { p in
                                Button { escolhida = p.id } label: {
                                    HStack(spacing: 8) {
                                        Bolinha(cor: Color(hex: p.color), tamanho: 10)
                                        Text(p.name).foregroundStyle(.white)
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 9)
                                    .background(Capsule().fill(escolhida == p.id ? Color.grupo2 : Color.clear))
                                    .overlay(Capsule().strokeBorder(escolhida == p.id ? Color.amarelo : Color.linha))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                Section {
                    SecureField("Senha", text: $senha)
                        .textContentType(.password)
                        .focused($focoSenha)
                        .submitLabel(.go)
                        .onSubmit(entrar)
                } footer: {
                    if !erro.isEmpty { Text(erro).foregroundStyle(Color.atrasado) }
                }
                Section {
                    Button(action: entrar) {
                        HStack { Spacer(); if entrando { ProgressView() } else { Text("Entrar").fontWeight(.semibold) }; Spacer() }
                    }
                    .disabled(senha.isEmpty || entrando)
                }
                Section {
                    DisclosureGroup("Servidor", isExpanded: $mostrarServidor) {
                        TextField("https://…", text: $endereco)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onSubmit(trocarServidor)
                        Button("Usar este endereço", action: trocarServidor)
                    }
                    .foregroundStyle(Color.secundario)
                }
            }
            .fundoPrumo()
            .task { endereco = loja.servidor.absoluteString; await carregar() }
        }
    }

    private func carregar() async {
        do {
            let m = try await loja.metodosDeEntrada()
            pessoas = m.users ?? []
            let ultima = UserDefaults.standard.string(forKey: "ultima-pessoa")
            escolhida = pessoas.contains { $0.id == ultima } ? ultima : pessoas.first?.id
            erro = ""
            focoSenha = true
        } catch {
            erro = "Não foi possível falar com o servidor. Confira a conexão."
        }
    }

    private func trocarServidor() {
        guard let url = URL(string: endereco.trimmingCharacters(in: .whitespaces)), url.scheme?.hasPrefix("http") == true else {
            erro = "Endereço inválido."; return
        }
        loja.servidor = url
        Task { await carregar() }
    }

    private func entrar() {
        guard !senha.isEmpty, !entrando else { return }
        entrando = true; erro = ""
        Task {
            do {
                try await loja.entrar(pessoa: pessoas.count > 1 ? escolhida : nil, senha: senha)
                senha = ""
            } catch {
                erro = error.localizedDescription == "Senha incorreta" ? "Senha incorreta." : error.localizedDescription
            }
            entrando = false
        }
    }
}
