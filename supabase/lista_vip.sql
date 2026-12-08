-- Lista VIP do GirlFit (página da bio). Rodado à mão no projeto glow-fit com
-- `npx supabase db query --linked -f lista_vip.sql` (de dentro de base-supabase).
-- Não é migração do app: o app não usa esta tabela.
--
-- Segurança: RLS ligada e nenhuma política. Ninguém de fora (anon/authenticated)
-- lê, altera ou apaga. A página só chama a função entrar_lista_vip, que só insere.

create table if not exists public.lista_vip (
	id bigint generated always as identity primary key,
	nome text not null check (char_length(btrim(nome)) between 1 and 60),
	email text not null check (
		char_length(email) <= 254
		and email ~ '^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$'
	),
	foco text not null check (foco in ('gluteo', 'barriga', 'corpo_todo')),
	local_treino text not null check (local_treino in ('casa', 'academia')),
	consentimento boolean not null check (consentimento),
	data timestamptz not null default now(),
	numero_na_fila integer not null unique
);

-- E-mail repetido (sem diferença de maiúscula/minúscula) é bloqueado.
create unique index if not exists lista_vip_email_unico on public.lista_vip (lower(email));

alter table public.lista_vip enable row level security;
revoke all on public.lista_vip from anon, authenticated;

create or replace function public.entrar_lista_vip(
	p_nome text,
	p_email text,
	p_foco text,
	p_local_treino text,
	p_consentimento boolean
) returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
	v_email text := lower(btrim(p_email));
	v_numero integer;
begin
	if coalesce(p_consentimento, false) is not true then
		raise exception 'sem_consentimento' using errcode = 'P0001';
	end if;

	if v_email !~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$' or char_length(v_email) > 254 then
		raise exception 'email_invalido' using errcode = 'P0001';
	end if;
	if char_length(btrim(coalesce(p_nome, ''))) not between 1 and 60 then
		raise exception 'nome_invalido' using errcode = 'P0001';
	end if;

	-- Um de cada vez, pro número da fila não repetir.
	lock table public.lista_vip in share row exclusive mode;

	if exists (select 1 from public.lista_vip where lower(email) = v_email) then
		raise exception 'email_repetido' using errcode = 'P0001';
	end if;

	select coalesce(max(numero_na_fila), 0) + 1 into v_numero from public.lista_vip;

	insert into public.lista_vip (nome, email, foco, local_treino, consentimento, numero_na_fila)
	values (btrim(p_nome), v_email, p_foco, p_local_treino, true, v_numero);

	return v_numero;
end;
$$;

revoke all on function public.entrar_lista_vip(text, text, text, text, boolean) from public;
grant execute on function public.entrar_lista_vip(text, text, text, text, boolean) to anon, authenticated;
