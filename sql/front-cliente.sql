-- ============================================================
-- Sistema de Assinaturas — FRONT DO CLIENTE (loja)
-- Rode este arquivo inteiro no SQL Editor do Supabase DEPOIS
-- do schema.sql. Pode rodar mais de uma vez (idempotente).
--
-- O que ele libera (e só isso):
--  1) Status público das quadras (horários, SEM nome/telefone).
--  2) Config pública da loja (nome, chave Pix, WhatsApp).
--     ATENÇÃO: a chave Pix fica PÚBLICA na loja — é o normal
--     para receber Pix (quem paga precisa ver a chave). Se não
--     quiser mostrar, deixe a chave Pix vazia nas Configurações
--     do painel e a opção Pix some da loja.
--  3) Cliente logado mexe SÓ nos próprios dados: seu cadastro,
--     suas assinaturas, suas cobranças (ver/criar pendente) e
--     suas reservas. Cliente NÃO vira admin e NÃO vê os outros.
-- As políticas do painel (membro_total etc.) não são tocadas.
-- ============================================================

-- ---------- vínculo cliente <-> conta de login ----------
alter table public.assinantes add column if not exists auth_user_id uuid references auth.users(id) on delete set null;
alter table public.reservas   add column if not exists auth_user_id uuid references auth.users(id) on delete set null;
create unique index if not exists idx_assinantes_auth_user
  on public.assinantes(auth_user_id) where auth_user_id is not null;
create index if not exists idx_reservas_auth_user on public.reservas(auth_user_id);

-- ---------- views públicas (sem dados pessoais) ----------
-- Views rodam com o dono (postgres) e expõem SÓ as colunas
-- listadas: visitante nunca lê nome/telefone de reservas nem
-- as demais configurações da loja.
create or replace view public.reservas_publico as
  select quadra_id, data, hora_inicio, hora_fim, status
  from public.reservas
  where status in ('reservada','ocupada')
    and data >= current_date - 1;

create or replace view public.loja_publico as
  select nome_loja, chave_pix, whatsapp
  from public.configuracoes
  order by created_at asc
  limit 1;

revoke all on public.reservas_publico from public;
revoke all on public.loja_publico from public;
grant select on public.reservas_publico to anon, authenticated;
grant select on public.loja_publico to anon, authenticated;

-- ---------- cliente: só os próprios dados ----------
-- Assinantes: criar/ver/editar apenas a própria linha.
drop policy if exists "cliente_assinante_select" on public.assinantes;
create policy "cliente_assinante_select" on public.assinantes
  for select to authenticated using (auth_user_id = auth.uid());
drop policy if exists "cliente_assinante_insert" on public.assinantes;
create policy "cliente_assinante_insert" on public.assinantes
  for insert to authenticated with check (auth_user_id = auth.uid());
drop policy if exists "cliente_assinante_update" on public.assinantes;
create policy "cliente_assinante_update" on public.assinantes
  for update to authenticated
  using (auth_user_id = auth.uid())
  with check (auth_user_id = auth.uid());

-- Assinaturas: ver e criar apenas para o próprio cadastro.
drop policy if exists "cliente_assinatura_select" on public.assinaturas;
create policy "cliente_assinatura_select" on public.assinaturas
  for select to authenticated
  using (exists (select 1 from public.assinantes a
                 where a.id = assinaturas.assinante_id and a.auth_user_id = auth.uid()));
drop policy if exists "cliente_assinatura_insert" on public.assinaturas;
create policy "cliente_assinatura_insert" on public.assinaturas
  for insert to authenticated
  with check (
    status in ('ativa','pausada')
    and exists (select 1 from public.assinantes a
                where a.id = assinaturas.assinante_id and a.auth_user_id = auth.uid())
    and exists (select 1 from public.planos p
                where p.id = assinaturas.plano_id and p.ativo = true)
  );

-- Cobranças: ver as próprias e criar SÓ pendente (quem dá baixa
-- é o painel, após conferir o Pix — cliente não se marca pago).
drop policy if exists "cliente_cobranca_select" on public.cobrancas;
create policy "cliente_cobranca_select" on public.cobrancas
  for select to authenticated
  using (exists (select 1 from public.assinantes a
                 where a.id = cobrancas.assinante_id and a.auth_user_id = auth.uid()));
drop policy if exists "cliente_cobranca_insert" on public.cobrancas;
create policy "cliente_cobranca_insert" on public.cobrancas
  for insert to authenticated
  with check (
    status = 'pendente' and pago_em is null
    and exists (select 1 from public.assinantes a
                where a.id = cobrancas.assinante_id and a.auth_user_id = auth.uid())
  );

-- Reservas: ver/criar/cancelar apenas as próprias, sempre
-- nascendo 'reservada' + pagamento 'pendente'.
drop policy if exists "cliente_reserva_select" on public.reservas;
create policy "cliente_reserva_select" on public.reservas
  for select to authenticated using (auth_user_id = auth.uid());
drop policy if exists "cliente_reserva_insert" on public.reservas;
create policy "cliente_reserva_insert" on public.reservas
  for insert to authenticated
  with check (
    auth_user_id = auth.uid()
    and status = 'reservada'
    and pagamento_status = 'pendente'
    and exists (select 1 from public.quadras q
                where q.id = reservas.quadra_id and q.ativa = true)
  );
drop policy if exists "cliente_reserva_update" on public.reservas;
create policy "cliente_reserva_update" on public.reservas
  for update to authenticated
  using (auth_user_id = auth.uid())
  with check (auth_user_id = auth.uid() and status in ('reservada','cancelada')
              and pagamento_status = 'pendente');

-- ---------- reserva do cliente: preço e conflito no banco ----------
-- Para reservas criadas pela loja (auth_user_id preenchido e
-- quem chama não é membro do painel): o valor é recalculado
-- pelo valor/hora da quadra (cliente não adultera o preço) e
-- horário sobreposto é recusado.
create or replace function public.proteger_reserva_cliente()
returns trigger language plpgsql security definer set search_path = public
as $$
declare v_hora numeric;
begin
  if new.auth_user_id is not null and not public.is_membro() then
    select valor_hora into v_hora from public.quadras where id = new.quadra_id;
    if v_hora is null then raise exception 'Quadra não encontrada.'; end if;
    new.valor := round(v_hora * extract(epoch from (new.hora_fim - new.hora_inicio)) / 3600.0, 2);
    new.status := 'reservada';
    new.pagamento_status := 'pendente';
    if exists (
      select 1 from public.reservas r
      where r.quadra_id = new.quadra_id and r.data = new.data
        and r.status in ('reservada','ocupada')
        and r.hora_inicio < new.hora_fim and new.hora_inicio < r.hora_fim
    ) then
      raise exception 'Esse horário acabou de ser reservado. Escolha outro horário.';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists trg_proteger_reserva_cliente on public.reservas;
create trigger trg_proteger_reserva_cliente
  before insert on public.reservas
  for each row execute function public.proteger_reserva_cliente();

-- ---------- trava estrutural do primeiro admin ----------
-- O painel cria contas com e-mail interno usuario@example.com;
-- clientes da loja usam e-mail de verdade. A reivindicação de
-- SuperAdmin passa a exigir o e-mail interno — conta de cliente
-- NUNCA vira admin, nem numa instalação nova com usuarios vazia.
-- (Com o admin já criado, o comportamento não muda.)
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
  if coalesce(auth.jwt() ->> 'email','') not like '%@example.com' then
    return jsonb_build_object('status','sem_acesso');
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
revoke all on function public.claim_first_admin(text) from public;
grant execute on function public.claim_first_admin(text) to authenticated;

-- ---------- CORREÇÃO 2026-12-13: cliente logado também lê planos/quadras ----------
-- As policies públicas originais eram só para anon; o cliente logado é
-- "authenticated" e caía fora, vendo a loja vazia.
drop policy if exists "cliente_planos_ativos" on public.planos;
create policy "cliente_planos_ativos" on public.planos
  for select to authenticated using (ativo = true);
drop policy if exists "cliente_quadras_ativas" on public.quadras;
create policy "cliente_quadras_ativas" on public.quadras
  for select to authenticated using (ativa = true);
grant select on public.reservas_publico to authenticated;
grant select on public.loja_publico to authenticated;
