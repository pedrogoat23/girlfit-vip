-- Lista VIP do GirlFit (página da bio). Rodado à mão no projeto glow-fit com
-- `npx supabase db query --linked -f lista_vip.sql` (de dentro de base-supabase).
-- Não é migração do app: o app não usa esta tabela.
--
-- Segurança: RLS ligada e nenhuma política. Ninguém de fora (anon/authenticated)
-- lê, altera ou apaga. A página só chama a função entrar_lista_vip, que só insere.
--
-- v2 (09/12/2026): foco virou lista de áreas (igual ao onboarding do app), e-mail
-- guardado já limpo (minúsculo, sem espaço), limite de 5 inscrições por hora por
-- conexão (contra robô) e a coluna `origem` (de onde veio: tiktok, instagram…).

-- Converte a tabela da v1 mantendo quem já entrou (gluteo -> bumbum, corpo_todo -> todo).
alter table public.lista_vip drop constraint if exists lista_vip_foco_check;
alter table public.lista_vip drop constraint if exists lista_vip_nome_check;
alter table public.lista_vip drop constraint if exists lista_vip_email_check;
alter table public.lista_vip alter column foco type text[] using array[
	case foco when 'gluteo' then 'bumbum' when 'corpo_todo' then 'todo' else foco end
];
update public.lista_vip set email = lower(btrim(email)), nome = regexp_replace(btrim(nome), '\s+', ' ', 'g');
alter table public.lista_vip add column if not exists origem text check (char_length(origem) <= 40);
alter table public.lista_vip add column if not exists conexao text;
alter table public.lista_vip add constraint lista_vip_nome_check check (char_length(nome) between 1 and 60);
alter table public.lista_vip add constraint lista_vip_email_check check (
	email = lower(email)
	and char_length(email) <= 254
	and email ~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$'
);
alter table public.lista_vip add constraint lista_vip_foco_check check (
	cardinality(foco) between 1 and 6
	and foco <@ array['todo', 'barriga', 'bumbum', 'pernas', 'bracos', 'costas']
);
drop index if exists public.lista_vip_email_unico;
create unique index lista_vip_email_unico on public.lista_vip (email);
create index if not exists lista_vip_conexao_data on public.lista_vip (conexao, data);

alter table public.lista_vip enable row level security;
revoke all on public.lista_vip from anon, authenticated;

-- Sem valor padrão em p_origem: assim a chamada antiga (5 campos) e a nova (6) nunca se confundem.
drop function if exists public.entrar_lista_vip(text, text, text[], text, boolean, text);
create function public.entrar_lista_vip(
	p_nome text,
	p_email text,
	p_foco text[],
	p_local_treino text,
	p_consentimento boolean,
	p_origem text
) returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
	v_nome text := regexp_replace(btrim(coalesce(p_nome, '')), '\s+', ' ', 'g');
	v_email text := lower(btrim(coalesce(p_email, '')));
	v_foco text[];
	v_ip text := split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1);
	v_conexao text;
	v_numero integer;
begin
	if coalesce(p_consentimento, false) is not true then
		raise exception 'sem_consentimento' using errcode = 'P0001';
	end if;
	if char_length(v_nome) not between 1 and 60 then
		raise exception 'nome_invalido' using errcode = 'P0001';
	end if;
	if char_length(v_email) > 254 or v_email !~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$' then
		raise exception 'email_invalido' using errcode = 'P0001';
	end if;

	-- "Corpo todo" vale sozinho; sem repetição.
	select array_agg(distinct f order by f) into v_foco from unnest(p_foco) f;
	if 'todo' = any(v_foco) then v_foco := array['todo']; end if;
	if v_foco is null or not (v_foco <@ array['todo', 'barriga', 'bumbum', 'pernas', 'bracos', 'costas']) then
		raise exception 'foco_invalido' using errcode = 'P0001';
	end if;

	v_conexao := case when v_ip = '' then null
		else encode(extensions.digest('girlfit-vip:' || btrim(v_ip), 'sha256'), 'hex') end;

	-- Um de cada vez, pro número da fila não repetir.
	lock table public.lista_vip in share row exclusive mode;

	if exists (select 1 from public.lista_vip where email = v_email) then
		raise exception 'email_repetido' using errcode = 'P0001';
	end if;
	if v_conexao is not null and (
		select count(*) from public.lista_vip where conexao = v_conexao and data > now() - interval '1 hour'
	) >= 5 then
		raise exception 'muitas_tentativas' using errcode = 'P0001';
	end if;

	select coalesce(max(numero_na_fila), 0) + 1 into v_numero from public.lista_vip;

	insert into public.lista_vip (numero_na_fila, nome, email, foco, local_treino, consentimento, origem, conexao)
	values (v_numero, v_nome, v_email, v_foco, p_local_treino, true, left(nullif(btrim(p_origem), ''), 40), v_conexao);

	return v_numero;
end;
$$;

revoke all on function public.entrar_lista_vip(text, text, text[], text, boolean, text) from public;
grant execute on function public.entrar_lista_vip(text, text, text[], text, boolean, text) to anon, authenticated;

-- Compatibilidade com a página v1 (foco em texto), pra quem ainda está com ela aberta.
create or replace function public.entrar_lista_vip(
	p_nome text, p_email text, p_foco text, p_local_treino text, p_consentimento boolean
) returns integer
language sql
security definer
set search_path = ''
as $$
	select public.entrar_lista_vip(p_nome, p_email,
		array[case p_foco when 'gluteo' then 'bumbum' when 'corpo_todo' then 'todo' else p_foco end],
		p_local_treino, p_consentimento, null::text);
$$;
revoke all on function public.entrar_lista_vip(text, text, text, text, boolean) from public;
grant execute on function public.entrar_lista_vip(text, text, text, text, boolean) to anon, authenticated;
