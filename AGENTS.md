# AGENTS.md

Guia para agentes de código (Claude Code, Codex, etc.) trabalhando neste repositório.

## O que é

`linear-notify` é um único script Python (`./linear-notify`, sem extensão, sem dependências externas, Python 3.9+) que roda no **WSL2**, consulta a API GraphQL do Linear e dispara **toasts do Windows** via `powershell.exe`. É agendado pelo Agendador de Tarefas do Windows. Leia o `README.md` para uso e instalação.

## Regras

- **Sem dependências de terceiros.** Só biblioteca padrão. Não adicione `requests`, `holidays`, BurntToast etc.
- **Nunca leia, imprima, logue ou commite a API key** (`~/.config/linear-notify/env`). Ao testar a API, carregue a variável no shell e imprima só campos não sensíveis.
- **Sem custo de LLM em runtime.** O script nunca chama modelo algum.
- **Sem dados de usuário/empresa no repositório:** nada de nomes, e-mails, workspaces ou URLs reais do Linear em código, testes, README ou exemplos. Use valores fictícios.
- Código e mensagens ao usuário em português (pt-BR); identificadores em inglês.
- Não faça commit/push sem o usuário pedir. Sem linhas de atribuição a IA em commits/PRs.

## Arquitetura (arquivo único)

| Parte | Função |
|---|---|
| `cmd_run` | fluxo: ativo? → dia útil/feriado/horário? → buscar → comparar com `seen` → toasts |
| `fetch_unread` | query `notifications(first: 50)`; descarta lidas, arquivadas e snoozed |
| `national_holidays`, `easter`, `is_off_day` | feriados nacionais calculados offline |
| `send_toast` + `TOAST_PS1` | payload JSON em base64 → `toast.ps1` (gerado em `%LOCALAPPDATA%\linear-notify\`) → WinRT toast |
| `cmd_install` | gera `run.vbs` (execução sem janela) e registra a tarefa `LinearNotify` |
| `load_state` / `save_state` | `~/.config/linear-notify/state.json`, escrita atômica |

## Fatos sobre a API do Linear (verificados)

- Auth: header `Authorization: <key>` (**sem** `Bearer` para chave pessoal).
- Inbox e reviews vêm do mesmo `notifications`. Review pedido = `type: pullRequestReviewRequested`, `__typename: PullRequestNotification`.
- O tipo `PullRequest` **não existe** no schema público; por isso usamos os campos genéricos `title`, `subtitle`, `url`, `inboxUrl`, que existem em toda notificação.
- Envie um `User-Agent` próprio (a borda do Linear/Cloudflare pode bloquear o padrão do cliente).

## Armadilhas

- `powershell.exe` e `cmd.exe` precisam de `cwd="/mnt/c"`; senão o WSL emite avisos de UNC path.
- `toast.ps1` é escrito com **BOM UTF-8**: o Windows PowerShell 5.1 lê como ANSI sem ele e quebra acentos/emoji.
- Não passe título/corpo como argumentos soltos para o PowerShell (quebra com aspas): use o payload base64.
- `scenario='reminder'` exige ao menos um botão no toast (existe o "Dispensar").
- Atributos do XML do toast devem ser escapados (`[Security.SecurityElement]::Escape`).
- Janela horária é inclusiva (`start <= agora <= end`) e usa `America/Sao_Paulo`, não o fuso do WSL.
- Carnaval/Corpus Christi são ponto facultativo e ficam de fora de propósito (`extra_off_days` cobre).
- A distro e o caminho do script entram no `run.vbs` no `install`; se mover o repo, rode `linear-notify install` de novo.

## Como testar

```bash
python3 -m unittest discover -s tests -v   # lógica pura: feriados, janela, parsing
linear-notify run --force --dry            # consulta real, sem notificar nem gravar
linear-notify test                         # toast real no Windows
```

Mudou algo no fluxo de `run`? Teste também `off`, `off --until <amanhã>` e `on` com `status` entre cada um.
