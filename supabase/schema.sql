create table public.classes (
    id text primary key default gen_random_uuid()::text,
    name text not null check (char_length(trim(name)) between 1 and 100),
    access_code text unique
        check (access_code is null or access_code ~ '^[A-Z0-9]{6,12}$'),
    owner_id uuid not null references auth.users (id) on delete cascade,
    has_schedule boolean not null default false,
    subjects jsonb not null default '[]'::jsonb,
    cells jsonb not null default '{}'::jsonb,
    times jsonb not null default '[]'::jsonb,
    created_at timestamptz not null default now(),
    check (jsonb_typeof(subjects) = 'array'),
    check (jsonb_typeof(cells) = 'object'),
    check (jsonb_typeof(times) = 'array')
);

create table public.class_members (
    class_id text not null references public.classes (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    display_name text not null default '',
    access_code text,
    schedule jsonb,
    created_at timestamptz not null default now(),
    primary key (class_id, user_id),
    check (schedule is null or jsonb_typeof(schedule) = 'object')
);

create table public.tasks (
    id text primary key default gen_random_uuid()::text,
    user_id uuid not null default auth.uid()
        references auth.users (id) on delete cascade,
    day text not null check (day in (
        'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'
    )),
    subject text not null,
    message text not null
        check (char_length(trim(message)) between 1 and 500),
    color text not null,
    week_start date not null,
    is_exam boolean not null default false,
    completed boolean not null default false,
    schedule_id text references public.classes (id) on delete set null,
    created_at timestamptz not null default now()
);

create table public.reminders (
    id text primary key default gen_random_uuid()::text,
    user_id uuid not null default auth.uid()
        references auth.users (id) on delete cascade,
    subject text not null,
    message text not null
        check (char_length(trim(message)) between 1 and 500),
    completed boolean not null default false,
    schedule_id text references public.classes (id) on delete set null,
    created_at timestamptz not null default now()
);

create index class_members_user_created_at_idx
    on public.class_members (user_id, created_at desc);
create index tasks_user_created_at_idx
    on public.tasks (user_id, created_at desc);
create index tasks_class_user_idx
    on public.tasks (schedule_id, user_id);
create index reminders_user_created_at_idx
    on public.reminders (user_id, created_at desc);
create index reminders_class_user_idx
    on public.reminders (schedule_id, user_id);

create function public.is_class_member(p_class_id text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.class_members
        where class_id = p_class_id
          and user_id = (select auth.uid())
    );
$$;

create function public.create_class(
    p_name text,
    p_access_code text,
    p_has_schedule boolean,
    p_subjects jsonb,
    p_cells jsonb,
    p_times jsonb
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    new_class_id text;
    current_user_id uuid := (select auth.uid());
begin
    if current_user_id is null then
        raise exception 'Inicia sesión para crear una clase.';
    end if;
    if p_access_code !~ '^[A-Z0-9]{6,12}$' then
        raise exception 'El código debe tener entre 6 y 12 letras o números.';
    end if;

    insert into public.classes (
        name, access_code, owner_id, has_schedule, subjects, cells, times
    ) values (
        trim(p_name), p_access_code, current_user_id, p_has_schedule,
        coalesce(p_subjects, '[]'::jsonb), coalesce(p_cells, '{}'::jsonb),
        coalesce(p_times, '[]'::jsonb)
    )
    returning id into new_class_id;

    insert into public.class_members (class_id, user_id, display_name, access_code)
    values (
        new_class_id,
        current_user_id,
        coalesce(
            nullif(trim(auth.jwt() -> 'user_metadata' ->> 'full_name'), ''),
            nullif(split_part(auth.jwt() ->> 'email', '@', 1), ''),
            'Usuario'
        ),
        p_access_code
    );
    return new_class_id;
end;
$$;

create function public.join_class_by_code(
    p_access_code text,
    p_display_name text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    found_class_id text;
    current_user_id uuid := (select auth.uid());
begin
    if current_user_id is null then
        raise exception 'Inicia sesión para unirte a una clase.';
    end if;

    select id into found_class_id
    from public.classes
    where access_code = upper(trim(p_access_code));

    if found_class_id is null then
        raise exception 'No se ha encontrado ninguna clase con ese código.';
    end if;

    insert into public.class_members (class_id, user_id, display_name, access_code)
    values (
        found_class_id,
        current_user_id,
        trim(p_display_name),
        upper(trim(p_access_code))
    )
    on conflict (class_id, user_id) do nothing;

    return found_class_id;
end;
$$;

revoke all on function public.is_class_member(text) from public;
revoke all on function public.create_class(text, text, boolean, jsonb, jsonb, jsonb)
    from public;
revoke all on function public.join_class_by_code(text, text) from public;

alter table public.classes enable row level security;
alter table public.class_members enable row level security;
alter table public.tasks enable row level security;
alter table public.reminders enable row level security;

grant select on public.classes to authenticated;
grant update (name) on public.classes to authenticated;
grant select, delete on public.class_members to authenticated;
grant update (display_name, schedule) on public.class_members to authenticated;
grant select, insert, update, delete on public.tasks to authenticated;
grant select, insert, update, delete on public.reminders to authenticated;
grant execute on function public.is_class_member(text) to authenticated;
grant execute on function public.create_class(text, text, boolean, jsonb, jsonb, jsonb)
    to authenticated;
grant execute on function public.join_class_by_code(text, text) to authenticated;

create policy "Class members can read their classes"
    on public.classes for select to authenticated
    using ((select public.is_class_member(id)));

create policy "Class members can rename their classes"
    on public.classes for update to authenticated
    using ((select public.is_class_member(id)))
    with check ((select public.is_class_member(id)));

create policy "Class members can read member records"
    on public.class_members for select to authenticated
    using ((select public.is_class_member(class_id)));

create policy "Users can update their own class schedule"
    on public.class_members for update to authenticated
    using ((select auth.uid()) = user_id)
    with check ((select auth.uid()) = user_id);

create policy "Users can leave classes"
    on public.class_members for delete to authenticated
    using ((select auth.uid()) = user_id);

create policy "Users can read their tasks and class members' tasks"
    on public.tasks for select to authenticated
    using (
        user_id = (select auth.uid())
        or (
            schedule_id is not null
            and (select public.is_class_member(schedule_id))
            and exists (
                select 1
                from public.class_members as member
                where member.class_id = tasks.schedule_id
                  and member.user_id = tasks.user_id
            )
        )
    );

create policy "Users can create their own tasks"
    on public.tasks for insert to authenticated
    with check (
        user_id = (select auth.uid())
        and (schedule_id is null or (select public.is_class_member(schedule_id)))
    );

create policy "Users can update their own tasks"
    on public.tasks for update to authenticated
    using (user_id = (select auth.uid()))
    with check (
        user_id = (select auth.uid())
        and (schedule_id is null or (select public.is_class_member(schedule_id)))
    );

create policy "Users can delete their own tasks"
    on public.tasks for delete to authenticated
    using (user_id = (select auth.uid()));

create policy "Users can read their reminders and class members' reminders"
    on public.reminders for select to authenticated
    using (
        user_id = (select auth.uid())
        or (
            schedule_id is not null
            and (select public.is_class_member(schedule_id))
            and exists (
                select 1
                from public.class_members as member
                where member.class_id = reminders.schedule_id
                  and member.user_id = reminders.user_id
            )
        )
    );

create policy "Users can create their own reminders"
    on public.reminders for insert to authenticated
    with check (
        user_id = (select auth.uid())
        and (schedule_id is null or (select public.is_class_member(schedule_id)))
    );

create policy "Users can update their own reminders"
    on public.reminders for update to authenticated
    using (user_id = (select auth.uid()))
    with check (
        user_id = (select auth.uid())
        and (schedule_id is null or (select public.is_class_member(schedule_id)))
    );

create policy "Users can delete their own reminders"
    on public.reminders for delete to authenticated
    using (user_id = (select auth.uid()));
