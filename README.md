# linear-notify

Avisa no **Windows** (toast com som, que fica na tela até você dispensar) quando chega algo novo no **Inbox** ou em **Reviews** do [Linear](https://linear.app), mesmo se você usa o Linear só no navegador.

> English: a tiny dependency-free Python script that polls Linear's GraphQL API for unread notifications (inbox + review requests) and raises a Windows toast with sound from WSL2. It only runs on business days, outside Brazilian national holidays, within a time window (default 09:00–17:30 America/Sao_Paulo), and has an on/off switch with an optional "resume on date".

Inclui um **ícone na bandeja do sistema** (ao lado do relógio) para ativar/desativar com o botão direito, sem digitar comando.

Custo zero de IA/tokens: é um script comum, sem LLM e sem dependências além do Python 3.9+.

## Como funciona

```
Agendador de Tarefas do Windows (a cada 5 min)
        └─► wscript run.vbs (sem janela) ─► wsl.exe ─► linear-notify run
                                                          ├─ ativo?  dia útil?  feriado?  09:00–17:30?
                                                          ├─ API GraphQL do Linear (notificações não lidas)
                                                          ├─ compara com state.json (IDs já avisados)
                                                          └─ powershell.exe ─► toast.ps1 ─► toast + som
```

- O ícone da bandeja (`windows/tray.ps1`) sobe no logon do Windows e apenas chama `linear-notify on/off/status --json` por `wsl.exe`; o estado continua em um só lugar (`state.json`).
- Inbox e reviews usam a mesma consulta (`notifications`). Pedido de review chega como `pullRequestReviewRequested`.
- Clicar em **Abrir** no toast leva direto à issue/review no navegador padrão.
- Mais de 3 novidades de uma vez viram um único toast de resumo.
- Feriados nacionais (fixos + Sexta-feira Santa) são calculados no próprio script. Carnaval e Corpus Christi são ponto facultativo e **não** entram; use `extra_off_days` para eles.
- Nenhum módulo do Windows é instalado: o toast usa a API nativa WinRT via Windows PowerShell 5.1.

## Requisitos

- Windows 10/11 com **WSL2** (distro com Python 3.9+; o script usa `zoneinfo`).
- O disco `C:` montado em `/mnt/c` (padrão do WSL).
- Você logado no Windows (toast precisa de sessão interativa).
- Uma API key pessoal do Linear.

## Instalação

```bash
# 1. Clonar e colocar no PATH
git clone git@github.com:<seu-usuario>/linear-notify.git ~/linear-notify
mkdir -p ~/.local/bin
ln -s ~/linear-notify/linear-notify ~/.local/bin/linear-notify
# (garanta que ~/.local/bin está no PATH)

# 2. Guardar a API key sem ela aparecer na tela nem no histórico
#    Gere em: Linear > Settings > Security & access > Personal API keys
mkdir -p ~/.config/linear-notify && chmod 700 ~/.config/linear-notify
read -rsp "Linear API key: " K && echo
(umask 077; printf 'LINEAR_API_KEY=%s\n' "$K" > ~/.config/linear-notify/env); unset K
chmod 600 ~/.config/linear-notify/env

# 3. Testar (deve aparecer um toast com som)
linear-notify test

# 4. Ver o que ele avisaria agora, sem notificar nem gravar nada
linear-notify run --force --dry

# 5. Registrar no Windows: tarefa agendada + ícone da bandeja
linear-notify install
linear-notify status
```

O `install` também sobe o ícone da bandeja. Use `linear-notify install --no-tray` se não quiser o ícone.

Na primeira execução (e sempre que reativar) ele **não** dispara tudo que já estava não lido: marca como visto e manda um único toast com o resumo das pendências.

## Ícone na bandeja

Depois do `install` aparece um círculo com um **L** ao lado do relógio:

| Cor | Significado |
|---|---|
| verde | ativo |
| cinza | desativado (o tooltip mostra quando volta, se houver data) |
| âmbar | ativo, mas com erro na última checagem (ou sem resposta do WSL) |

Clique (esquerdo ou direito) para abrir o menu: **Ativo** (liga/desliga), **Desativar até…** (calendário; volta sozinho no dia escolhido), **Abrir Inbox no Linear**, **Enviar toast de teste** e **Sair**. O ícone atualiza o estado a cada 30 s.

> No Windows 11, ícones novos ficam escondidos no "^" da bandeja. Arraste o ícone para a área visível uma vez (igual a qualquer app de bandeja).

Ele sobe sozinho a cada logon (tarefa `LinearNotifyTray`). **Sair** fecha o ícone até o próximo logon; para reabrir agora, rode `linear-notify install`. Isso não afeta os avisos: quem notifica é a tarefa `LinearNotify`, não o ícone.

## Uso

| Comando | Efeito |
|---|---|
| `linear-notify status` | estado, janela, última checagem, último erro, tarefas no Windows (`--json` para máquina) |
| `linear-notify off` | desativa até `on` |
| `linear-notify off --until 2026-12-20` | desativa e volta sozinho nesse dia (férias, atestado) |
| `linear-notify on` | reativa |
| `linear-notify test` | toast de teste |
| `linear-notify run [--force] [--dry]` | uma checagem (é o que o agendador chama) |
| `linear-notify install [--no-tray]` / `uninstall` | registra / remove a tarefa `LinearNotify` e o ícone da bandeja |

A tarefa continua registrada quando está `off`; a cada execução o script lê o estado e sai na hora. Não precisa mexer no Agendador do Windows.

## Configuração (opcional)

Copie `config.example.json` para `~/.config/linear-notify/config.json`:

| Chave | Padrão | Descrição |
|---|---|---|
| `start` / `end` | `09:00` / `17:30` | janela diária (fuso `America/Sao_Paulo`) |
| `extra_off_days` | `[]` | datas `AAAA-MM-DD` sem aviso (recesso, ponto facultativo) |
| `sound` | `ms-winsoundevent:Notification.Reminder` | som do toast ([lista de sons](https://learn.microsoft.com/windows/apps/design/shell/tiles-and-notifications/toast-schema#audio)) |
| `max_individual_toasts` | `3` | acima disso vira um toast de resumo |

O intervalo de 5 min e o fuso estão como constantes no topo de `linear-notify` (`INTERVAL_MIN`, `TZ`). Depois de mudar o intervalo, rode `linear-notify install` de novo.

## Onde ficam as coisas

| O quê | Onde |
|---|---|
| API key | `~/.config/linear-notify/env` (`600`, fora do git) |
| Estado (ligado/desligado, IDs vistos, erros) | `~/.config/linear-notify/state.json` |
| `toast.ps1` e `run.vbs` gerados | `%LOCALAPPDATA%\linear-notify\` |
| `tray.ps1`, `tray.vbs`, `tray.log` | `%LOCALAPPDATA%\linear-notify\` (o log só registra erros do ícone) |
| Tarefas agendadas | `LinearNotify` (a cada 5 min) e `LinearNotifyTray` (no logon) |

## Solução de problemas

- **Toast não aparece:** desative o Assistente de Foco / Não Perturbe, ou permita notificações do "Windows PowerShell" em *Configurações > Sistema > Notificações*.
- **`linear-notify status` mostra erro:** rode `linear-notify run --force --dry` para ver a mensagem. 401 = chave inválida/expirada; gere outra e regrave o `env`.
- **Nada chega fora do horário:** é esperado. O que chegar à noite/fim de semana é avisado na primeira checagem do próximo dia útil dentro da janela.
- **Tarefa "NÃO INSTALADA":** rode `linear-notify install`.
- **Ícone não aparece:** procure no "^" da bandeja; veja `%LOCALAPPDATA%\linear-notify\tray.log`; `linear-notify status` mostra se a tarefa `LinearNotifyTray` está `Running`.
- **Ícone âmbar com "sem resposta do WSL":** a distro não respondeu em 20 s; abra o WSL e confira `linear-notify status`.
- **Caminho com espaço:** o `wsl.exe` não trata aspas em `-d`/`-e`; mantenha o repositório em um caminho sem espaços.
- **Aviso de falha:** após 3 falhas seguidas (ex.: chave revogada) você recebe um toast de alerta.

## Desenvolvimento

```bash
python3 -m unittest discover -s tests -v

# ícone da bandeja, sem interface: consulta o status e liga/desliga temporariamente
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LOCALAPPDATA%\linear-notify\tray.ps1" -Distro <distro> -Exe <caminho>/linear-notify -SelfTest
```

Veja `AGENTS.md` para convenções e armadilhas.

## Desinstalar

```bash
linear-notify uninstall
rm -rf ~/.config/linear-notify ~/.local/bin/linear-notify
# (o uninstall já remove as duas tarefas e fecha o ícone) e apague %LOCALAPPDATA%\linear-notify no Windows
```

## Licença

MIT. Veja `LICENSE`.
