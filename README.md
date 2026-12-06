# Arara Mail

Cliente de e-mail Android do ecossistema Arara, em Flutter. Código aberto, sob a
[MPL 2.0](LICENSE).

Por enquanto o serviço é usado só pela equipe Arara: o app entra em contas que
já existem, e a criação de endereços aparece como **em breve**.

## Como funciona

- **Protocolo:** fala [JMAP](https://jmap.io) (RFC 8620/8621) direto com o
  servidor Stalwart em `mail.araravpn.com.br`. Não usa intermediários.
- **Login:** na própria tela do app, com endereço, senha e, se a conta tiver,
  código de dois fatores. A senha vai uma única vez para a API de login do
  servidor, que devolve um código OAuth 2.0 trocado por tokens com PKCE. A senha
  não é guardada; os tokens ficam no Keystore do Android e podem ser revogados
  no servidor.
- **Privacidade:**
  - o HTML das mensagens abre numa WebView sem JavaScript, com uma CSP que não
    deixa nada ser baixado da internet;
  - imagens externas só carregam quando você toca em "Carregar", e mesmo assim
    os pixels de rastreamento (1×1 e ocultos) são removidos;
  - os links abrem fora do app.
- **Tempo real:** com o app aberto, usa o WebSocket do JMAP (RFC 8887). Com o
  app fechado, faz uma verificação a cada ~15 min (WorkManager), com
  notificação local.
- **Cache:** guarda as pastas e a primeira página de cada lista em SQLite, então
  o app abre sem esperar a rede.

## Recursos

- Pastas do sistema e pastas próprias: criar, renomear e apagar.
- Lista agrupada por conversa, com estrela, anexos e indicador de não lida.
- Deslizar para arquivar, apagar, marcar como lida ou dar estrela, com as ações
  configuráveis.
- Seleção múltipla, mover e marcar como spam.
- Busca no servidor.
- Leitura da conversa, com anexos e imagens embutidas.
- Escrever, responder, responder a todos e encaminhar, com anexos, sugestão de
  contatos e rascunho salvo ao sair.
- Assinatura, resposta automática de férias, tema escuro/claro e bloqueio por
  biometria ou PIN.

Não é baseado em código de outro cliente. A interface usa padrões comuns de
apps de e-mail, com a identidade visual do Arara.

## Compilar

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

A assinatura de release usa `android/key.properties`, que fica fora do git, ou
as variáveis `ANDROID_KEYSTORE_PATH`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD` e `ANDROID_STORE_PASSWORD`. Sem elas, o APK sai assinado
com a chave de debug.

### CI (GitHub Actions)

A cada push e pull request, o CI roda a análise e os testes e gera o APK. A
cada tag `v*`, gera o APK assinado e anexa à release, se estes secrets
estiverem cadastrados no repositório:

| Secret | Conteúdo |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | o arquivo `.jks` em base64 |
| `ANDROID_KEY_ALIAS` | alias da chave |
| `ANDROID_KEY_PASSWORD` | senha da chave |
| `ANDROID_STORE_PASSWORD` | senha do keystore |
