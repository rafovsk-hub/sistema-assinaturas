# Sistema de Assinaturas — Loja de Assinaturas (estilo NextFit)

Sistema MVP para celular e desktop: painel administrativo para criar **planos, valores e descrições**, gerenciar **assinantes** e **cobranças**, com dashboard de receita (MRR), **cobrança automática opcional** (Pix Automático/cartão recorrente), **quadras e locações avulsas** com status ao vivo, vitrine do cliente e cobrança pelo WhatsApp com Pix.

Mesmo padrão do projeto **Escala**: código no GitHub, deploy automático no Cloudflare, banco no Supabase. Sem etapa de build — é HTML/CSS/JS puro.

## Estrutura

```
index.html              → página inicial (link para o painel)
admin/index.html        → painel administrativo (PWA instalável)
admin/manifest.webmanifest, admin/sw.js, admin/icon.svg
sql/schema.sql          → tabelas e segurança do banco
```

---

## Passo a passo para colocar no ar

### 1. Criar o repositório no GitHub
1. Acesse github.com logado na sua conta e clique em **New repository**.
2. Nome: **`sistema-assinaturas`** (público ou privado, tanto faz).
3. Crie o repositório vazio (sem README) e me avise — eu subo os arquivos para você, ou você envia esta pasta pelo botão **Add file → Upload files**.

### 2. Criar o projeto no Supabase
1. Acesse supabase.com e crie um **novo projeto** (ex.: nome `sistema-assinaturas`). Guarde a senha do banco que ele pedir.
2. Quando o projeto abrir, vá em **SQL Editor → New query**.
3. Cole **todo** o conteúdo de `sql/schema.sql` e clique em **Run**. Deve aparecer "Success".
4. Vá em **Authentication → Entrar/Provedores** (Sign In / Providers) e, na seção de inscrições:
   - **Desligue** "Confirmar e-mail" (Confirm email) — o login é por usuário, sem e-mail de verdade.
   - **Deixe ligado** "Permitir que novos usuários se inscrevam" (Allow new users to sign up) — é assim que a conta do administrador é criada na primeira vez, e o futuro front do cliente também vai precisar dele. Isso é seguro porque o banco só dá acesso ao painel para quem está na tabela `usuarios` (a primeira conta vira SuperAdmin; as demais você cria na tela Usuários); contas criadas por fora não enxergam assinantes nem cobranças.
5. Vá em **Project Settings → API** e copie:
   - **Project URL** (ex.: `https://abcdefgh.supabase.co`)
   - **Chave pública** — "publishable key" (ou "anon public" nos projetos antigos).

### 3. Colar as chaves no código
Abra `admin/index.html` e, bem no topo do JavaScript, troque os dois placeholders:

```js
const SUPABASE_URL = 'COLE_AQUI_A_URL_DO_SUPABASE';
const SUPABASE_ANON_KEY = 'COLE_AQUI_A_CHAVE_PUBLICA';
```

> A chave pública pode ficar no código sem problema: quem protege os dados é o banco (RLS). Visitante sem login só enxerga os planos ativos — assinantes, cobranças e configurações (incluindo a chave Pix) ficam fechados, e conta criada depois do primeiro acesso não ganha acesso ao painel.

Se preferir, me mande a URL e a chave que eu colo e já subo tudo pronto.

### 4. Publicar no Cloudflare (deploy automático)
Do mesmo jeito da Escala, você tem duas opções:

**Opção A — GitHub Actions (igual à Escala, reaproveita seu token):**
1. No repositório, crie o arquivo `.github/workflows/deploy.yml` pela interface web do GitHub (o token de integração não consegue criar workflow).
2. Cadastre os secrets `CLOUDFLARE_API_TOKEN` e `CLOUDFLARE_ACCOUNT_ID` em **Settings → Secrets and variables → Actions** (pode ser o mesmo token da Escala).
3. A partir daí, todo push na branch `main` publica sozinho em ~40 segundos.

**Opção B — Cloudflare Pages conectado ao GitHub:**
1. No painel do Cloudflare: **Workers & Pages → Create → Pages → Connect to Git**.
2. Escolha o repositório `sistema-assinaturas`, branch `main`, sem comando de build, diretório de saída `/` (raiz).
3. Deploy. O Cloudflare publica a cada push automaticamente.

### 5. Primeiro acesso
1. Abra o link publicado e entre em **/admin/**.
2. Toque em **"Primeiro acesso? Criar conta do administrador"**, escolha usuário e senha e crie a conta. **Faça isso logo que o link nascer, antes de compartilhar o endereço com qualquer pessoa**: a primeira conta criada vira a SuperAdmin da loja; depois, só entra quem você criar na tela **Usuários**, com as permissões que você liberar.
3. Crie o primeiro plano (ou use um modelo pronto: academia, clínica, barbearia, escola) e cadastre o primeiro assinante.

> **Já tinha rodado o schema antes?** Rode o `sql/schema.sql` atualizado de novo no SQL Editor — ele é idempotente e adiciona usuários/permissões, integrações, a coluna `categoria` dos planos, as colunas de **cobrança automática** e da **régua de lembretes**, e as tabelas **`quadras`** e **`reservas`**, sem apagar nada. Quem já era administrador vira **SuperAdmin** automaticamente.

---

## Usuários e permissões

- **Primeira conta = SuperAdmin** (acesso total). Depois, só entra quem for criado na tela **Usuários** do painel — conta criada por fora não enxerga nada.
- Em **Usuários → + Novo usuário**, você cria login e senha da pessoa (sem e-mail) e marca as permissões por módulo/função: Dashboard; Planos (ver / editar); Assinantes (ver / editar); Cobranças (ver / dar baixa e cobrar); **Quadras (ver / editar); Reservas (ver / criar e baixar)**; Vitrine; Configurações; Usuários; Integrações.
- Quem não tem uma permissão nem vê o módulo no menu, e os botões de ação somem.
- Usuário pode ser **desativado** (não entra mais) e reativado; ninguém é excluído. Ninguém altera as próprias permissões, só o SuperAdmin mexe em outro SuperAdmin, e o último SuperAdmin ativo não pode ser desativado — o banco barra, não é só a tela.
- Cada um troca a própria senha em **Configurações → Conta**. Se alguém esquecer a senha, desative e crie outro usuário (a senha dos outros não é resetável pelo painel).

## Integrações de pagamento/banco (pré-implementadas)

Na tela **Integrações** (só SuperAdmin ou quem tiver a permissão) ficam as chaves de cada provedor, guardadas na tabela protegida `integracoes` do banco — visitante e usuário comum nunca enxergam. Campo de chave secreta vazio ao salvar = mantém a já guardada (mostra só os últimos 4 dígitos).

- **Pix direto (seu banco)** — já funciona de verdade: informe chave, recebedor e cidade; nas **Cobranças**, o botão **Pix copia e cola** gera o código BR Code com o valor exato, e a cobrança pelo WhatsApp já inclui o código. A confirmação continua manual (botão Baixa) até ligar o webhook do banco/PSP.
- **Mercado Pago** — pegue o **Access Token** e a **Public Key** em mercadopago.com.br → Seu negócio → Configurações → Credenciais (use as credenciais de produção quando for cobrar de verdade). Cole na tela e ative.
- **Stripe** — Secret Key e Publishable Key em dashboard.stripe.com → Developers → API keys.
- **Asaas** — API Key em asaas.com → Configurações → Integrações.
- **Pagar.me** — API Key no painel Pagar.me → Configurações → Chaves.

**Próximo passo para cobrar online de verdade:** a chamada à API do provedor (criar preferência/cobrança) e a confirmação automática rodam numa **Edge Function do Supabase** com **webhook** — é lá que a chave secreta deve morar, nunca no navegador do cliente. A camada `Pagamentos` no código já está preparada com o ponto exato de cada provedor, e a tabela `cobrancas` já tem `provedor`, `provedor_id` e `link_pagamento` para guardar o retorno. Isso entra junto com o front do cliente.

---

## Cobrança automática (opcional, sem obrigatoriedade)

Ninguém é obrigado a aderir: o padrão é **manual** (Pix copia e cola, boleto ou link + lembretes). Para quem quiser, na ficha do assinante (ou já ao assinar) você liga **⚡ Cobrança automática** e escolhe:

- **Pix Automático** — o aluno autoriza uma única vez no banco dele; depois cada mensalidade é debitada sozinha (ele pode revogar quando quiser). Marque "Aluno já autorizou" quando ele confirmar.
- **Cartão recorrente** — débito mensal no cartão. No painel só ficam **bandeira + últimos 4 dígitos**; número completo e CVV **nunca** são guardados (o cartão fica tokenizado no gateway, campo `cartao_token`).
- **Gateway** que debita: Asaas, Mercado Pago, Pagar.me ou Stripe (chaves na tela Integrações).

Na ficha, o selo mostra **Manual / ⚡ Pix Automático / 💳 Cartão ••••1234**. Em **Cobranças** há o filtro **⚡ Automáticas** e o botão **Processar automáticas**, que mostra a prévia do dia: o que seria debitado e quais lembretes da régua sairiam. **Nada é cobrado de verdade ainda** — o débito real roda numa **Edge Function com cron + webhook** do gateway (ponto exato comentado em `Pagamentos.processarCobrancasAutomaticas()`), junto com o front do cliente.

**Régua de cobrança** (Configurações): lembrete X dias antes, aviso no vencimento, cobrança Y dias depois, pelo WhatsApp com Pix copia e cola — vale para quem paga manualmente.

## Quadras e locações avulsas

- **Quadras** (menu novo): cadastre cada quadra com **valor por hora**; ativar/desativar e excluir (com reservas, só desativa). Quadra **não tem modalidade** — ela é multiuso e serve para tudo (a coluna `modalidade` continua no banco, sem uso, só para não apagar dado).
- **Reservas**: agenda por dia, por quadra — cliente avulso ou assinante, data, início/fim, **valor calculado automaticamente** (valor/hora × duração, editável), com **bloqueio de conflito** de horário na mesma quadra. Ações: cliente entrou (ocupada), concluir, **Pix copia e cola** da reserva, marcar pago e cancelar.
- **Dashboard — painel "🏐 Quadras agora"**: card por quadra com status ao vivo — **🟢 Livre**, **🟡 Reservada** (próxima reserva de hoje, com horário e cliente) ou **🔴 Ocupada** (até que horas e quem está jogando) — mais a lista de **reservas de hoje**. Atualiza sozinho a cada minuto.
- Permissões próprias: `quadras_ver`, `quadras_editar`, `reservas_ver`, `reservas_editar`. Visitante sem login só enxerga quadras ativas (para a futura reserva online); **reservas nunca são públicas**.

---

## O que já funciona no painel

- **Dashboard**: MRR (receita recorrente mensal), assinantes ativos, recebido no mês, cobranças vencidas, gráfico de receita dos últimos 6 meses e próximas cobranças.
- **Planos**: criar/editar/excluir, valor, período (mensal, trimestral, semestral, anual ou personalizado em dias), **categoria/modalidade** (ex.: Vôlei de Areia, Futevôlei, Beach Tennis — texto livre com sugestões), descrição, benefícios, matrícula, teste grátis, cor, destaque e ativar/desativar. Modelos prontos para começar rápido, incluindo os de beach sports.
- **Assinantes**: cadastro, busca, **filtro por categoria e por plano** (com contagem por categoria no topo: "Vôlei de Areia · 32", "Futevôlei · 18"…), **paginação de 15 por página**, ficha completa — assinar em um plano (gera a primeira cobrança), pausar, retomar, renovar (gera nova cobrança) e cancelar (cancela as pendentes).
- **Cobranças**: filtros (todas/pendentes/vencidas/**⚡ automáticas**/pagas), alerta de vencidas, baixa manual, **Pix copia e cola** com valor exato, cobrança no WhatsApp já com o código Pix e prévia do motor automático.
- **Cobrança automática opcional**: Pix Automático ou cartão recorrente por assinatura (desligado por padrão, sem obrigatoriedade), selo na ficha, régua de lembretes configurável.
- **Quadras e reservas**: cadastro de quadras com valor/hora, agenda de locações avulsas com conflito bloqueado, Pix da reserva e painel **Quadras agora** (Livre/Reservada/Ocupada) no dashboard.
- **Usuários**: login/senha por pessoa, permissões personalizadas por módulo/função, ativar/desativar, SuperAdmin protegido no banco.
- **Integrações**: Mercado Pago, Pix direto, Stripe, Asaas e Pagar.me pré-implementados (chaves na tabela protegida; Pix direto já gerando cobrança).
- **Vitrine**: prévia de como o cliente verá os planos no celular, **agrupados por categoria/modalidade** quando os planos têm categoria.
- **Configurações**: nome da loja, chave Pix, WhatsApp, **régua de cobrança** (lembretes) e troca de senha.
- **PWA**: instalável no celular e no desktop (menu do navegador → Instalar app).

## Próximas etapas (combinadas)

1. **Front do cliente** (`/loja/`): o cliente se cadastra, escolhe o plano, paga online e reserva quadra avulsa.
2. **Pagamento online + débito automático real**: Edge Function com cron chamando o gateway (Asaas/Mercado Pago/Efí) e webhook dando baixa sozinho; envio automático da régua de lembretes no WhatsApp.

Deploy automático via GitHub Actions + Cloudflare Workers (push na main publica).
