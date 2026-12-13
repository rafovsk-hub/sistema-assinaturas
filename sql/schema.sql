-- ============================================================
-- Sistema de Assinaturas — schema do banco (Supabase)
-- Rode este arquivo inteiro no SQL Editor do Supabase.
-- Pode rodar mais de uma vez sem quebrar (idempotente).
-- Inclui: planos/assinantes/assinaturas/cobranças/configurações,
-- usuários do painel com permissões por módulo, integrações
-- de pagamento (Mercado Pago, Pix, Stripe, Asaas, Pagar.me),
-- cobrança automática OPCIONAL (Pix Automático/cartão recorrente),
-- régua de lembretes e quadras/reservas (locações avulsas).
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- PLANOS ----------
create table if not exists public.planos (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  descricao text default '',
  preco numeric(10,2) not null default 0,
  periodo text not null default 'mensal',        -- mensal | trimestral | semestral | anual | personalizado
  periodo_dias integer not null default 30,      -- usado quando periodo = 'personalizado'
  beneficios jsonb not null default '[]'::jsonb, -- lista de textos
  matricula numeric(10,2) not null default 0,
  teste_gratis_dias integer not null default 0,
  cor text not null default '#c6f135',
  destaque boolean not null default false,
  ativo boolean not null default true,
  ordem integer not null default 0,
  created_at timestamptz not null default now()
);

-- ---------- ASSINANTES (clientes) ----------
create table if not exists public.assinantes (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  telefone text default '',
  email text default '',
  cpf text default '',
  observacoes text default '',
  created_at timestamptz not null default now()
);

-- ---------- ASSINATURAS (cliente x plano) ----------
create table if not exists public.assinaturas (
  id uuid primary key default gen_random_uuid(),
  assinante_id uuid not null references public.assinantes(id) on delete cascade,
  plano_id uuid not null references public.planos(id),
  status text not null default 'ativa',          -- ativa | pausada | inadimplente | cancelada
  inicio date not null default current_date,
  proximo_vencimento date,
  cancelada_em timestamptz,
  created_at timestamptz not null default now()
);

-- ---------- COBRANÇAS ----------
create table if not exists public.cobrancas (
  id uuid primary key default gen_random_uuid(),
  assinatura_id uuid references public.assinaturas(id) on delete cascade,
  assinante_id uuid references public.assinantes(id) on delete cascade,
  plano_id uuid references public.planos(id),
  valor numeric(10,2) not null default 0,
  vencimento date not null default current_date,
  status text not null default 'pendente',       -- pendente | paga | cancelada
  pago_em date,
  forma_pagamento text default '',               -- pix | cartao | dinheiro | gateway
  created_at timestamptz not null default now()
);
-- colunas da camada de pagamentos (gateway)
alter table public.cobrancas add column if not exists provedor text default '';       -- mercado_pago | pix | stripe | asaas | pagarme
alter table public.cobrancas add column if not exists provedor_id text default '';    -- id da cobrança no provedor
alter table public.cobrancas add column if not exists link_pagamento text default ''; -- checkout/link gerado
-- categoria/modalidade do plano (ex.: Vôlei de Areia, Futevôlei, Beach Tennis)
alter table public.planos add column if not exists categoria text default '';

-- ---------- COBRANÇA AUTOMÁTICA (OPCIONAL, nunca obrigatória) ----------
-- Desligado (padrão): o aluno paga manualmente (Pix/boleto/link).
-- Ligado: débito automático no vencimento via gateway, só para
-- quem aderiu. Cartão NUNCA é guardado aqui: só o token do gateway
-- + bandeira/últimos 4 dígitos para exibição.
alter table public.assinaturas add column if not exists cobranca_automatica boolean not null default false;
alter table public.assinaturas add column if not exists metodo_automatico text default '';  -- pix_automatico | cartao_recorrente
alter table public.assinaturas add column if not exists gateway text default '';            -- asaas | mercado_pago | pagarme | stripe
alter table public.assinantes add column if not exists cartao_token text default '';       -- token no gateway (preenchido pela integração)
alter table public.assinantes add column if not exists cartao_bandeira text default '';
alter table public.assinantes add column if not exists cartao_final text default '';       -- só últimos 4 dígitos
alter table public.assinantes add column if not exists pix_automatico_autorizado boolean not null default false;

-- ---------- CONFIGURAÇÕES DA LOJA ----------
create table if not exists public.configuracoes (
  id uuid primary key default gen_random_uuid(),
  nome_loja text not null default 'Minha Loja',
  chave_pix text default '',
  whatsapp text default '',
  created_at timestamptz not null default now()
);

-- régua de cobrança (lembretes de quem paga manualmente)
-- (depois do create acima: numa base nova, alter antes do create quebra o script)
alter table public.configuracoes add column if not exists lembrete_dias_antes integer not null default 3;
alter table public.configuracoes add column if not exists lembrete_no_vencimento boolean not null default true;
alter table public.configuracoes add column if not exists lembrete_dias_depois integer not null default 2;
alter table public.configuracoes add column if not exists enviar_whatsapp boolean not null default true;

-- ---------- ÍNDICES ----------
create index if not exists idx_assinaturas_assinante on public.assinaturas(assinante_id);
create index if not exists idx_cobrancas_assinante   on public.cobrancas(assinante_id);
create index if not exists idx_cobrancas_vencimento  on public.cobrancas(vencimento);
create index if not exists idx_cobrancas_status      on public.cobrancas(status);
create index if not exists idx_planos_categoria      on public.planos(categoria);

-- ============================================================
-- USUÁRIOS DO PAINEL + PERMISSÕES POR MÓDULO/FUNÇÃO
-- "authenticated" sozinho NÃO é acesso: qualquer pessoa pode criar
-- conta no Supabase Auth (o cadastro fica ligado para o front do
-- cliente). Acesso ao painel exige linha ativa nesta tabela.
-- A PRIMEIRA conta criada vira SuperAdmin; as demais só entram se
-- um administrador criar o usuário na tela "Usuários" do painel.
-- Chaves de permissão (jsonb):
--   dashboard, planos_ver, planos_editar, assinantes_ver,
--   assinantes_editar, cobrancas_ver, cobrancas_baixar,
--   quadras_ver, quadras_editar, reservas_ver, reservas_editar,
--   vitrine, configuracoes, usuarios, integracoes
-- SuperAdmin tem todas.
-- ============================================================
create table if not exists public.usuarios (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique,
  nome text not null default '',
  super_admin boolean not null default false,
  permissoes jsonb not null default '{}'::jsonb,
  ativo boolean not null default true,
  created_at timestamptz not null default now()
);

-- Migração: quem já era admin na tabela antiga (public.admins)
-- vira SuperAdmin em public.usuarios.
do $$
begin
  if to_regclass('public.admins') is not null then
    insert into public.usuarios (id, username, nome, super_admin, permissoes, ativo)
    select user_id, coalesce(nullif(username,''), 'admin'), coalesce(nullif(username,''), 'Admin'), true, '{}'::jsonb, true
    from public.admins
    on conflict (id) do nothing;
  end if;
end $$;

create or replace function public.is_membro()
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.usuarios where id = auth.uid() and ativo); $$;

create or replace function public.is_super_admin()
returns boolean language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.usuarios where id = auth.uid() and ativo and super_admin); $$;

create or replace function public.tem_permissao(p text)
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.usuarios
    where id = auth.uid() and ativo
      and (super_admin or coalesce((permissoes ->> p)::boolean, false))
  );
$$;

-- compatibilidade com o nome antigo
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public
as $$ select public.is_membro(); $$;

-- Chamado pelo painel após login/cadastro:
-- - se já tem perfil ativo, retorna o perfil;
-- - se a tabela está vazia, quem chamou vira SuperAdmin (1º acesso);
-- - senão, retorna sem_acesso (conta comum, sem painel).
drop function if exists public.claim_first_admin(text);
create or replace function public.claim_first_admin(p_username text default '')
returns jsonb language plpgsql security definer set search_path = public
as $$
declare u public.usuarios;
begin
  if auth.uid() is null then return jsonb_build_object('status','sem_acesso'); end if;
  select * into u from public.usuarios where id = auth.uid();
  if found then
    if not u.ativo then return jsonb_build_object('status','inativo'); end if;
    return jsonb_build_object('status','ok','id',u.id,'username',u.username,'nome',u.nome,
      'super_admin',u.super_admin,'permissoes',u.permissoes,'ativo',u.ativo);
  end if;
  perform pg_advisory_xact_lock(hashtext('sistema-assinaturas-first-admin'));
  if exists (select 1 from public.usuarios) then
    return jsonb_build_object('status','sem_acesso');
  end if;
  insert into public.usuarios (id, username, nome, super_admin, permissoes, ativo)
  values (auth.uid(), coalesce(nullif(p_username,''),'admin'), coalesce(nullif(p_username,''),'Admin'), true, '{}'::jsonb, true)
  returning * into u;
  return jsonb_build_object('status','ok','id',u.id,'username',u.username,'nome',u.nome,
    'super_admin',u.super_admin,'permissoes',u.permissoes,'ativo',u.ativo);
end;
$$;

-- Proteções: ninguém se promove nem altera as próprias permissões;
-- só SuperAdmin mexe em outro SuperAdmin ou concede super_admin;
-- o último SuperAdmin ativo não pode ser desativado nem rebaixado.
create or replace function public.proteger_usuarios()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if new.super_admin and not public.is_super_admin()
       and exists (select 1 from public.usuarios) then
      raise exception 'Só o SuperAdmin pode criar outro SuperAdmin.';
    end if;
    return new;
  end if;
  -- UPDATE
  if old.id = auth.uid() and not public.is_super_admin() then
    if new.super_admin is distinct from old.super_admin
       or new.permissoes is distinct from old.permissoes
       or new.ativo is distinct from old.ativo then
      raise exception 'Você não pode alterar suas próprias permissões.';
    end if;
  end if;
  if old.super_admin and not public.is_super_admin() then
    raise exception 'Só o SuperAdmin pode alterar outro SuperAdmin.';
  end if;
  if old.super_admin and old.ativo and (not new.ativo or not new.super_admin) then
    if (select count(*) from public.usuarios where super_admin and ativo) <= 1 then
      raise exception 'O último SuperAdmin ativo não pode ser desativado nem rebaixado.';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_proteger_usuarios on public.usuarios;
create trigger trg_proteger_usuarios
  before insert or update on public.usuarios
  for each row execute function public.proteger_usuarios();

revoke all on function public.is_membro() from public;
revoke all on function public.is_super_admin() from public;
revoke all on function public.tem_permissao(text) from public;
revoke all on function public.is_admin() from public;
revoke all on function public.claim_first_admin(text) from public;
grant execute on function public.is_membro() to authenticated;
grant execute on function public.is_super_admin() to authenticated;
grant execute on function public.tem_permissao(text) to authenticated;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.claim_first_admin(text) to authenticated;

-- ============================================================
-- INTEGRAÇÕES DE PAGAMENTO/BANCO (pré-implementadas)
-- Uma linha por provedor; config jsonb guarda as chaves/campos.
-- ATENÇÃO: chave secreta idealmente mora no servidor (Edge
-- Function). Neste MVP ela fica nesta tabela protegida por RLS
-- (só SuperAdmin ou quem tem a permissão "integracoes"; nunca
-- anon). Ao ligar o pagamento online de verdade, migrar as
-- chamadas para uma Edge Function com webhook de confirmação.
-- ============================================================
create table if not exists public.integracoes (
  id uuid primary key default gen_random_uuid(),
  provedor text not null unique,  -- mercado_pago | pix | stripe | asaas | pagarme
  ativo boolean not null default false,
  config jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================
-- QUADRAS E RESERVAS (locações avulsas)
-- Quadra com valor/hora; reserva com cliente (avulso ou
-- assinante), data e horário. Status ao vivo no dashboard:
-- Livre / Reservada / Ocupada (calculado pela hora atual).
-- ============================================================
create table if not exists public.quadras (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  modalidade text default '',                    -- Vôlei de Areia | Futevôlei | Beach Tennis | ...
  valor_hora numeric(10,2) not null default 0,
  ativa boolean not null default true,
  observacoes text default '',
  created_at timestamptz not null default now()
);

create table if not exists public.reservas (
  id uuid primary key default gen_random_uuid(),
  quadra_id uuid not null references public.quadras(id) on delete cascade,
  assinante_id uuid references public.assinantes(id) on delete set null,  -- null = cliente avulso
  cliente_nome text not null,
  cliente_telefone text default '',
  data date not null default current_date,
  hora_inicio time not null,
  hora_fim time not null,
  valor numeric(10,2) not null default 0,        -- valor_hora x duração (editável)
  status text not null default 'reservada',      -- reservada | ocupada | concluida | cancelada
  pagamento_status text not null default 'pendente', -- pendente | pago
  observacoes text default '',
  created_at timestamptz not null default now(),
  constraint reservas_horario_valido check (hora_fim > hora_inicio)
);
create index if not exists idx_reservas_quadra_data on public.reservas(quadra_id, data);
create index if not exists idx_reservas_data        on public.reservas(data);

-- ---------- SEGURANÇA (RLS) ----------
-- Membro ativo do painel: dados da loja (permissões finas são
-- aplicadas na interface; o banco separa membro x não-membro).
-- Usuários: cada um vê a si; quem tem "usuarios"/SuperAdmin vê e
-- gerencia todos. Integrações: só "integracoes"/SuperAdmin.
-- Público (anon): só LÊ planos ativos (vitrine). Configurações
-- NÃO são públicas (a chave Pix pode ser o CPF do dono).
alter table public.usuarios      enable row level security;
alter table public.integracoes   enable row level security;
alter table public.planos        enable row level security;
alter table public.assinantes    enable row level security;
alter table public.assinaturas   enable row level security;
alter table public.cobrancas     enable row level security;
alter table public.configuracoes enable row level security;
alter table public.quadras       enable row level security;
alter table public.reservas      enable row level security;

drop policy if exists "usuarios_select" on public.usuarios;
create policy "usuarios_select" on public.usuarios
  for select to authenticated
  using (id = auth.uid() or public.tem_permissao('usuarios'));
drop policy if exists "usuarios_insert" on public.usuarios;
create policy "usuarios_insert" on public.usuarios
  for insert to authenticated
  with check (public.tem_permissao('usuarios'));
drop policy if exists "usuarios_update" on public.usuarios;
create policy "usuarios_update" on public.usuarios
  for update to authenticated
  using (public.tem_permissao('usuarios') or id = auth.uid())
  with check (public.tem_permissao('usuarios') or id = auth.uid());
-- sem policy de delete: usuário é desativado, nunca excluído.

drop policy if exists "integracoes_total" on public.integracoes;
create policy "integracoes_total" on public.integracoes
  for all to authenticated
  using (public.tem_permissao('integracoes'))
  with check (public.tem_permissao('integracoes'));

do $$
declare t text;
begin
  foreach t in array array['planos','assinantes','assinaturas','cobrancas','configuracoes','quadras','reservas'] loop
    execute format('drop policy if exists "admin_total" on public.%I', t);
    execute format('drop policy if exists "membro_total" on public.%I', t);
    execute format('create policy "membro_total" on public.%I for all to authenticated using (public.is_membro()) with check (public.is_membro())', t);
  end loop;
end $$;

drop policy if exists "publico_planos_ativos" on public.planos;
create policy "publico_planos_ativos" on public.planos
  for select to anon using (ativo = true);

drop policy if exists "publico_configuracoes" on public.configuracoes;

-- Público (anon): só LÊ quadras ativas (futura reserva online).
-- Reservas NUNCA são públicas (nome/telefone de clientes).
drop policy if exists "publico_quadras_ativas" on public.quadras;
create policy "publico_quadras_ativas" on public.quadras
  for select to anon using (ativa = true);

-- ---------- PERMISSÕES DE TABELA ----------
grant select, insert, update on public.usuarios to authenticated;
grant select, insert, update, delete on public.integracoes to authenticated;
grant select, insert, update, delete on public.planos        to authenticated;
grant select, insert, update, delete on public.assinantes    to authenticated;
grant select, insert, update, delete on public.assinaturas   to authenticated;
grant select, insert, update, delete on public.cobrancas     to authenticated;
grant select, insert, update, delete on public.configuracoes to authenticated;
grant select, insert, update, delete on public.quadras  to authenticated;
grant select, insert, update, delete on public.reservas to authenticated;
grant select on public.planos to anon;
grant select on public.quadras to anon;
revoke all on public.reservas from anon;
revoke all on public.configuracoes from anon;
revoke all on public.usuarios from anon;
revoke all on public.integracoes from anon;
