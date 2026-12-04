


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "aepm_anonymous_private";


ALTER SCHEMA "aepm_anonymous_private" OWNER TO "postgres";


CREATE EXTENSION IF NOT EXISTS "pg_cron" WITH SCHEMA "pg_catalog";






COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE EXTENSION IF NOT EXISTS "pg_stat_statements" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "supabase_vault" WITH SCHEMA "vault";






CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA "extensions";






CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."clean_text"("p_value" "text", "p_max" integer, "p_required" boolean) RETURNS "text"
    LANGUAGE "plpgsql" IMMUTABLE
    SET "search_path" TO ''
    AS $$
begin
    if p_value is null or p_value !~ '[^[:space:]]' then
        if p_required then raise exception 'Required field is blank.' using errcode = '22023'; end if;
        return null;
    end if;
    if length(p_value) > p_max then raise exception 'Field is too long.' using errcode = '22023'; end if;
    return btrim(p_value);
end;
$$;


ALTER FUNCTION "aepm_anonymous_private"."clean_text"("p_value" "text", "p_max" integer, "p_required" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."has_role"("p_role" bigint) RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    select exists(select 1 from public.user_tbl u
        where u.user_id::text = auth.uid()::text and u.role_id = p_role
          and lower(u.account_status) = 'active');
$$;


ALTER FUNCTION "aepm_anonymous_private"."has_role"("p_role" bigint) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."investigation_json"("p_investigation_id" bigint) RETURNS "jsonb"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    select jsonb_build_object('investigation_id',i.investigation_id,'report_id',i.report_id,
      'investigation_note',i.investigation_note,'administrator_id',i.administrator_id,
      'previous_status',i.previous_status,'new_status',i.new_status,
      'resolution',i.resolution,'created_at',i.created_at,'updated_at',i.updated_at)
    from public.investigation_tbl i join public.anonymous_report_tbl r on r.report_id=i.report_id
    where i.investigation_id=p_investigation_id;
$$;


ALTER FUNCTION "aepm_anonymous_private"."investigation_json"("p_investigation_id" bigint) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."message_json"("p_message_id" bigint) RETURNS "jsonb"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    select jsonb_build_object('message_id',m.message_id,'report_id',m.report_id,'sender_type',m.sender_type,
      'message_text',m.message_text,'sent_at',m.sent_at,'is_read',m.is_read)
    from public.anonymous_message_tbl m where m.message_id=p_message_id;
$$;


ALTER FUNCTION "aepm_anonymous_private"."message_json"("p_message_id" bigint) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."reference_id"("p_reference" "text") RETURNS "uuid"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    select r.report_id from public.anonymous_report_tbl r
    where length(p_reference) between 1 and 50 and p_reference ~ '[^[:space:]]'
      and r.reference_hash=encode(sha256(convert_to(p_reference,'UTF8')),'hex');
$$;


ALTER FUNCTION "aepm_anonymous_private"."reference_id"("p_reference" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."report_json"("p_report_id" "uuid") RETURNS "jsonb"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    select jsonb_build_object('report_id',r.report_id,'report_category',r.report_category,'subject',r.subject,
      'report_description',r.report_description,'evidence_file',r.evidence_file,'case_status',r.case_status,
      'submitted_at',r.submitted_at,'updated_at',r.updated_at,
      'resolution',case when r.case_status in ('Resolved','Closed') then r.resolution else null end)
    from public.anonymous_report_tbl r where r.report_id=p_report_id;
$$;


ALTER FUNCTION "aepm_anonymous_private"."report_json"("p_report_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."require_role"("p_role" bigint) RETURNS "void"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    if not aepm_anonymous_private.has_role(p_role) then
        raise exception 'Anonymous reporting access denied.' using errcode = '42501';
    end if;
end;
$$;


ALTER FUNCTION "aepm_anonymous_private"."require_role"("p_role" bigint) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."send_message"("p_report_id" "uuid", "p_sender" "text", "p_content" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare v_status text; v_message public.anonymous_message_tbl;
begin
    select case_status into v_status from public.anonymous_report_tbl where report_id = p_report_id for update;
    if not found then raise exception 'Report unavailable.' using errcode = 'P0002'; end if;
    if v_status = 'Closed' then raise exception 'Closed report cannot receive messages.' using errcode = '22023'; end if;
    insert into public.anonymous_message_tbl(report_id,sender_type,message_text,sender_admin_id)
      values (p_report_id,p_sender,aepm_anonymous_private.clean_text(p_content,5000,true),
        case when p_sender='Administrator' then auth.uid() else null end) returning * into v_message;
    update public.anonymous_report_tbl set updated_at = clock_timestamp() where report_id = p_report_id;
    return aepm_anonymous_private.message_json(v_message.message_id);
end;
$$;


ALTER FUNCTION "aepm_anonymous_private"."send_message"("p_report_id" "uuid", "p_sender" "text", "p_content" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "aepm_anonymous_private"."touch_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
begin new.updated_at:=clock_timestamp(); return new; end;
$$;


ALTER FUNCTION "aepm_anonymous_private"."touch_updated_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_add_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_current_user uuid := auth.uid();
    v_current_role integer;
    v_target_role integer;
    v_target_manager uuid;
    v_conversation_type text;
begin

    if v_current_user is null then
        raise exception 'You must be logged in.';
    end if;

    select conversation_type
    into v_conversation_type
    from public.chat_conversation_tbl
    where conversation_id = p_conversation_id
      and is_active = true
    limit 1;

    if v_conversation_type is null then
        raise exception 'Conversation not found.';
    end if;

    if v_conversation_type <> 'TEAM' then
        raise exception 'Members can only be added to team chats.';
    end if;

    if not exists (
        select 1
        from public.chat_member_tbl
        where conversation_id = p_conversation_id
          and user_id = v_current_user
          and member_role = 'OWNER'
          and is_active = true
    ) then
        raise exception 'Only the team owner can add members.';
    end if;

    select role_id
    into v_current_role
    from public.user_tbl
    where user_id = v_current_user;

    select role_id, manager_id
    into v_target_role, v_target_manager
    from public.user_tbl
    where user_id = p_user_id
      and account_status = 'Active'
    limit 1;

    if v_target_role is null then
        raise exception 'Selected user is unavailable.';
    end if;

    if v_current_role = 2 then

        if v_target_role = 1 then
            null;

        elsif v_target_role = 3
              and v_target_manager = v_current_user then
            null;

        else
            raise exception
                'Manager can only add Admin or employees assigned to them.';
        end if;

    elsif v_current_role <> 1 then

        raise exception
            'Only Admin or Manager can manage team members.';
    end if;

    insert into public.chat_member_tbl (
        conversation_id,
        user_id,
        member_role,
        joined_at,
        is_active
    )
    values (
        p_conversation_id,
        p_user_id,
        'MEMBER',
        now(),
        true
    )
    on conflict (
        conversation_id,
        user_id
    )
    do update
    set
        is_active = true,
        member_role =
            case
                when chat_member_tbl.member_role = 'OWNER'
                    then 'OWNER'
                else 'MEMBER'
            end;

    update public.chat_conversation_tbl
    set updated_at = now()
    where conversation_id = p_conversation_id;

end;
$$;


ALTER FUNCTION "public"."aepm_add_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_admin_report_messages"("p_report_id" "uuid") RETURNS TABLE("message_id" bigint, "sender_type" "text", "message_text" "text", "sent_at" timestamp with time zone, "is_read" boolean)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin

    perform public.aepm_anonymous_require_admin();


    update public.anonymous_message_tbl as target_message
    set is_read = true
    where target_message.report_id = p_report_id
      and target_message.sender_type = 'Anonymous Reporter'
      and target_message.is_read = false;


    return query

    select
        m.message_id,
        m.sender_type::text,
        m.message_text,
        m.sent_at,
        m.is_read

    from public.anonymous_message_tbl m

    where m.report_id = p_report_id

    order by
        m.sent_at asc,
        m.message_id asc;

end;
$$;


ALTER FUNCTION "public"."aepm_admin_report_messages"("p_report_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_anonymous_current_role_id"() RETURNS integer
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    select u.role_id::integer from public.user_tbl u
    where u.user_id=auth.uid() and lower(u.account_status)='active' limit 1;
$$;


ALTER FUNCTION "public"."aepm_anonymous_current_role_id"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_anonymous_investigation_history"("p_report_id" "uuid") RETURNS TABLE("investigation_id" bigint, "report_id" "uuid", "administrator_id" "uuid", "investigation_note" "text", "previous_status" "text", "new_status" "text", "resolution" "text", "created_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    perform public.aepm_anonymous_require_admin();


    return query

    select
        i.investigation_id,
        i.report_id,
        i.administrator_id,
        i.investigation_note,
        i.previous_status::text,
        i.new_status::text,
        i.resolution,
        i.created_at,
        i.updated_at

    from public.investigation_tbl i

    where i.report_id = p_report_id

    order by
        i.created_at asc,
        i.investigation_id asc;

end;
$$;


ALTER FUNCTION "public"."aepm_anonymous_investigation_history"("p_report_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_anonymous_reference_hash"("p_reference" "text") RETURNS "text"
    LANGUAGE "plpgsql" IMMUTABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    if p_reference is null or length(p_reference)=0 or length(p_reference)>50 then return null; end if;
    return pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(p_reference,'UTF8')),'hex');
end;
$$;


ALTER FUNCTION "public"."aepm_anonymous_reference_hash"("p_reference" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_anonymous_require_admin"() RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    if auth.uid() is null or public.aepm_anonymous_current_role_id() is distinct from 1 then
        raise exception 'Administrator access required.' using errcode='42501';
    end if;
end;
$$;


ALTER FUNCTION "public"."aepm_anonymous_require_admin"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_anonymous_require_employee"() RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    if auth.uid() is null or public.aepm_anonymous_current_role_id() is distinct from 3 then
        raise exception 'Employee access required.' using errcode='42501';
    end if;
end;
$$;


ALTER FUNCTION "public"."aepm_anonymous_require_employee"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_anonymous_set_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    new.updated_at := now();

    return new;

end;
$$;


ALTER FUNCTION "public"."aepm_anonymous_set_updated_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_anonymous_valid_transition"("p_old_status" "text", "p_new_status" "text") RETURNS boolean
    LANGUAGE "sql" IMMUTABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$

    select
        case

            when p_old_status = p_new_status
                then true

            when p_old_status = 'Submitted'
             and p_new_status = 'Under Review'
                then true

            when p_old_status = 'Under Review'
             and p_new_status = 'Under Investigation'
                then true

            when p_old_status = 'Under Investigation'
             and p_new_status = 'Resolved'
                then true

            when p_old_status = 'Resolved'
             and p_new_status = 'Closed'
                then true

            else false

        end;

$$;


ALTER FUNCTION "public"."aepm_anonymous_valid_transition"("p_old_status" "text", "p_new_status" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_auto_generate_daily_qr"() RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$

DECLARE
    v_now timestamptz := now();
    v_today date;
    v_start timestamptz;
    v_expiry timestamptz;

    v_qr_id uuid;
    v_created_at timestamptz;
    v_existing_expiry timestamptz;
    v_status varchar;

BEGIN

    -- ==============================================
    -- 1. MALAYSIA DATE
    -- ==============================================

    v_today :=
        (v_now AT TIME ZONE 'Asia/Kuala_Lumpur')::date;

    -- 8:00 AM MYT
    v_start :=
        (v_today::timestamp + interval '8 hours')
        AT TIME ZONE 'Asia/Kuala_Lumpur';

    -- 10:00 PM MYT
    v_expiry :=
        (v_today::timestamp + interval '22 hours')
        AT TIME ZONE 'Asia/Kuala_Lumpur';

    -- ==============================================
    -- 2. PREVENT CONCURRENT GENERATION
    -- ==============================================

    PERFORM pg_catalog.pg_advisory_xact_lock(782341);

    -- ==============================================
    -- 3. VALID GENERATION HOURS
    -- ==============================================

    IF v_now < v_start OR v_now >= v_expiry THEN
        RETURN;
    END IF;

    -- ==============================================
    -- 4. FIND TODAY'S EXISTING QR
    -- ==============================================

    SELECT
        q.qr_id,
        q.created_at,
        q.expires_at,
        q.status
    INTO
        v_qr_id,
        v_created_at,
        v_existing_expiry,
        v_status

    FROM public.attendance_qr_code_tbl q

    WHERE (
        q.created_at AT TIME ZONE 'Asia/Kuala_Lumpur'
    )::date = v_today

    LIMIT 1
    FOR UPDATE;

    -- ==============================================
    -- 5. REUSE OR REPAIR TODAY'S QR
    -- ==============================================

    IF v_qr_id IS NOT NULL THEN

        -- Already valid, no need to regenerate
        IF v_status = 'Active'
           AND v_created_at >= v_start
           AND v_existing_expiry = v_expiry
        THEN
            RETURN;
        END IF;

        -- Repair today's existing QR
        -- Keep qr_id unchanged
        UPDATE public.attendance_qr_code_tbl
        SET
            qr_token = (
                pg_catalog.gen_random_uuid()::text ||
                pg_catalog.gen_random_uuid()::text
            ),
            created_at = v_now,
            expires_at = v_expiry,
            status = 'Active'
        WHERE qr_id = v_qr_id;

        RETURN;

    END IF;

    -- ==============================================
    -- 6. EXPIRE PREVIOUS QR
    -- ==============================================

    UPDATE public.attendance_qr_code_tbl
    SET status = 'Expired'
    WHERE status = 'Active';

    -- ==============================================
    -- 7. GENERATE NEW QR
    -- ==============================================

    INSERT INTO public.attendance_qr_code_tbl (
        qr_id,
        qr_token,
        created_by,
        created_at,
        expires_at,
        status
    )
    VALUES (
        pg_catalog.gen_random_uuid(),
        (
            pg_catalog.gen_random_uuid()::text ||
            pg_catalog.gen_random_uuid()::text
        ),
        NULL,
        v_now,
        v_expiry,
        'Active'
    );

END;

$$;


ALTER FUNCTION "public"."aepm_auto_generate_daily_qr"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_can_read_team_escalation"("p_task_id" "uuid", "p_employee_id" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    SET "row_security" TO 'off'
    AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.user_tbl manager
        JOIN public.user_tbl employee
            ON employee.manager_id = manager.user_id
        JOIN public.task_assignment_tbl assignment
            ON assignment.employee_id = employee.user_id
        JOIN public.task_tbl task
            ON task.task_id = assignment.task_id
        WHERE manager.user_id = auth.uid()
          AND manager.role_id = 2
          AND manager.account_status = 'Active'
          AND employee.user_id = p_employee_id
          AND task.task_id = p_task_id
          AND task.assignment_type = 'TEAM'
    );
$$;


ALTER FUNCTION "public"."aepm_can_read_team_escalation"("p_task_id" "uuid", "p_employee_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_can_view_attendance"("p_employee_id" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT
        EXISTS (
            SELECT 1
            FROM public.user_tbl AS u
            WHERE u.user_id = p_employee_id
              AND u.manager_id = auth.uid()
        );
$$;


ALTER FUNCTION "public"."aepm_can_view_attendance"("p_employee_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_chat_can_access_message"("p_message_id" "uuid", "p_user_id" "uuid" DEFAULT "auth"."uid"()) RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
    select exists (
        select 1
        from public.chat_message_tbl m
        join public.chat_member_tbl cm
          on cm.conversation_id = m.conversation_id
        where m.message_id = p_message_id
          and cm.user_id = p_user_id
          and cm.is_active = true
    );
$$;


ALTER FUNCTION "public"."aepm_chat_can_access_message"("p_message_id" "uuid", "p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_chat_can_upload_for_message"("p_message_id" "uuid", "p_conversation_id" "uuid", "p_user_id" "uuid" DEFAULT "auth"."uid"()) RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
    select exists (

        select 1

        from public.chat_message_tbl m

        join public.chat_member_tbl cm
          on cm.conversation_id =
             m.conversation_id

        where m.message_id =
              p_message_id

          and m.conversation_id =
              p_conversation_id

          and m.sender_id =
              p_user_id

          and cm.user_id =
              p_user_id

          and cm.is_active = true
    );
$$;


ALTER FUNCTION "public"."aepm_chat_can_upload_for_message"("p_message_id" "uuid", "p_conversation_id" "uuid", "p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_chat_is_member"("p_conversation_id" "uuid", "p_user_id" "uuid" DEFAULT "auth"."uid"()) RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
    select exists (
        select 1
        from public.chat_member_tbl cm
        where cm.conversation_id = p_conversation_id
          and cm.user_id = p_user_id
          and cm.is_active = true
    );
$$;


ALTER FUNCTION "public"."aepm_chat_is_member"("p_conversation_id" "uuid", "p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_chat_storage_conversation_id"("p_object_name" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" IMMUTABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    return split_part(
        p_object_name,
        '/',
        2
    )::uuid;

exception
    when others then
        return null;
end;
$$;


ALTER FUNCTION "public"."aepm_chat_storage_conversation_id"("p_object_name" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_chat_storage_message_id"("p_object_name" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" IMMUTABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    return split_part(
        p_object_name,
        '/',
        3
    )::uuid;

exception
    when others then
        return null;
end;
$$;


ALTER FUNCTION "public"."aepm_chat_storage_message_id"("p_object_name" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_chat_storage_user_id"("p_object_name" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" IMMUTABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    return split_part(
        p_object_name,
        '/',
        1
    )::uuid;

exception
    when others then
        return null;
end;
$$;


ALTER FUNCTION "public"."aepm_chat_storage_user_id"("p_object_name" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_checkout_attendance"() RETURNS TABLE("action_type" "text", "attendance_id" bigint, "attendance_status" character varying, "check_in_time" timestamp with time zone, "check_out_time" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user uuid := auth.uid();
    v_now timestamptz := now();
    v_today date;
    v_local_time time;

    v_existing public.attendance_record_tbl%ROWTYPE;
    v_result public.attendance_record_tbl%ROWTYPE;

BEGIN

    -- =====================================================
    -- 1. AUTHENTICATION
    -- =====================================================

    IF v_user IS NULL
       OR public.aepm_current_role_id() IS DISTINCT FROM 3
    THEN
        RAISE EXCEPTION 'Employee access required';
    END IF;


    -- =====================================================
    -- 2. MALAYSIA DATE AND TIME
    -- =====================================================

    v_today := (
        v_now AT TIME ZONE 'Asia/Kuala_Lumpur'
    )::date;

    v_local_time := (
        v_now AT TIME ZONE 'Asia/Kuala_Lumpur'
    )::time;


    -- =====================================================
    -- 3. ALLOW MANUAL CHECK OUT AFTER 10 PM
    -- =====================================================

    IF v_local_time < TIME '22:00' THEN
        RAISE EXCEPTION
            'Please scan QR Code to check out before 10 PM';
    END IF;


    -- =====================================================
    -- 4. PREVENT DUPLICATE CHECK OUT
    -- =====================================================

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(
            v_user::text,
            2718
        )
    );


    -- =====================================================
    -- 5. FIND TODAY'S CHECK-IN RECORD
    -- =====================================================

    SELECT *
    INTO v_existing
    FROM public.attendance_record_tbl ar
    WHERE ar.employee_id = v_user
      AND ar.attendance_date = v_today
    FOR UPDATE;


    IF NOT FOUND
       OR v_existing.check_in_time IS NULL
    THEN
        RAISE EXCEPTION
            'No check-in record found for today';
    END IF;


    IF v_existing.check_out_time IS NOT NULL THEN
        RAISE EXCEPTION
            'Already checked out today';
    END IF;


    -- =====================================================
    -- 6. CALCULATE OVERTIME
    -- WORKING TIME > 8 HOURS 30 MINUTES
    -- =====================================================

    UPDATE public.attendance_record_tbl ar
    SET
        check_out_time = v_now,

        overtime_minutes = GREATEST(
            0,
            FLOOR(
                EXTRACT(
                    EPOCH FROM (
                        v_now - v_existing.check_in_time
                    )
                ) / 60
            )::integer - 510
        )

    WHERE ar.attendance_id =
          v_existing.attendance_id

    RETURNING *
    INTO v_result;


    -- =====================================================
    -- 7. RETURN RESULT
    -- =====================================================

    RETURN QUERY
    SELECT
        'CHECK_OUT'::text,
        v_result.attendance_id,
        v_result.attendance_status,
        v_result.check_in_time,
        v_result.check_out_time;

END;
$$;


ALTER FUNCTION "public"."aepm_checkout_attendance"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_create_team_chat"("p_team_name" "text", "p_member_ids" "uuid"[]) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_creator_id uuid := auth.uid();
    v_creator_role integer;
    v_conversation_id uuid;
    v_member_id uuid;
    v_member_role integer;
    v_manager_id uuid;
begin

    if v_creator_id is null then
        raise exception 'You must be logged in.';
    end if;


    if p_team_name is null
       or length(trim(p_team_name)) < 3 then

        raise exception
            'Team name must contain at least 3 characters.';
    end if;


    select role_id
    into v_creator_role
    from public.user_tbl
    where user_id = v_creator_id
      and account_status = 'Active'
    limit 1;


    if v_creator_role is null then
        raise exception
            'Current user account is unavailable.';
    end if;


    -- Employee cannot create company team chat
    if v_creator_role not in (1, 2) then
        raise exception
            'Only Admin or Manager can create a team chat.';
    end if;


    insert into public.chat_conversation_tbl (
        conversation_type,
        conversation_name,
        private_key,
        created_by,
        is_active,
        created_at,
        updated_at
    )
    values (
        'TEAM',
        trim(p_team_name),
        null,
        v_creator_id,
        true,
        now(),
        now()
    )
    returning conversation_id
    into v_conversation_id;


    -- Creator automatically becomes OWNER
    insert into public.chat_member_tbl (
        conversation_id,
        user_id,
        member_role,
        joined_at,
        is_active
    )
    values (
        v_conversation_id,
        v_creator_id,
        'OWNER',
        now(),
        true
    );


    -- Add selected members
    if p_member_ids is not null then

        foreach v_member_id
        in array p_member_ids

        loop

            -- Ignore creator if included again
            if v_member_id = v_creator_id then
                continue;
            end if;


            select
                role_id,
                manager_id
            into
                v_member_role,
                v_manager_id
            from public.user_tbl
            where user_id = v_member_id
              and account_status = 'Active'
            limit 1;


            if v_member_role is null then
                raise exception
                    'One of the selected members is invalid or inactive.';
            end if;


            -- =================================================
            -- MANAGER RULE
            -- =================================================
            -- Manager can add:
            --   1. Admin
            --   2. Employees directly assigned to this Manager
            -- =================================================

            if v_creator_role = 2 then

                if v_member_role = 1 then
                    null;

                elsif v_member_role = 3
                      and v_manager_id = v_creator_id then
                    null;

                else
                    raise exception
                        'Manager can only add Admin or employees assigned to them.';
                end if;

            end if;


            insert into public.chat_member_tbl (
                conversation_id,
                user_id,
                member_role,
                joined_at,
                is_active
            )
            values (
                v_conversation_id,
                v_member_id,
                'MEMBER',
                now(),
                true
            )

            on conflict (
                conversation_id,
                user_id
            )
            do update
            set
                is_active = true,
                member_role = 'MEMBER';

        end loop;

    end if;


    return v_conversation_id;

end;
$$;


ALTER FUNCTION "public"."aepm_create_team_chat"("p_team_name" "text", "p_member_ids" "uuid"[]) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_current_role_id"() RETURNS bigint
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT u.role_id::bigint
    FROM public.user_tbl AS u
    WHERE u.user_id = auth.uid()
    LIMIT 1;
$$;


ALTER FUNCTION "public"."aepm_current_role_id"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_daily_task_before_update"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin

    new.updated_at := now();

    if new.task_status = 'Completed'
       and old.task_status is distinct from 'Completed'
    then

        new.completed_at := now();

    elsif new.task_status <> 'Completed'
       and old.task_status = 'Completed'
    then

        new.completed_at := null;

    end if;


    return new;

end;
$$;


ALTER FUNCTION "public"."aepm_daily_task_before_update"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_employee_report_messages"("p_reference_number" "text") RETURNS TABLE("message_id" bigint, "sender_type" "text", "message_text" "text", "sent_at" timestamp with time zone, "is_read" boolean)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_hash text;
    v_report_id uuid;
begin

    perform public.aepm_anonymous_require_employee();


    v_hash :=
        public.aepm_anonymous_reference_hash(
            p_reference_number
        );


    if v_hash is null then
        return;
    end if;


    select r.report_id
    into v_report_id
    from public.anonymous_report_tbl r
    where r.reference_hash = v_hash
    limit 1;


    if v_report_id is null then
        return;
    end if;


    update public.anonymous_message_tbl as target_message
    set is_read = true
    where target_message.report_id = v_report_id
      and target_message.sender_type = 'Administrator'
      and target_message.is_read = false;


    return query

    select
        m.message_id,
        m.sender_type::text,
        m.message_text,
        m.sent_at,
        m.is_read

    from public.anonymous_message_tbl m

    where m.report_id = v_report_id

    order by
        m.sent_at asc,
        m.message_id asc;

end;
$$;


ALTER FUNCTION "public"."aepm_employee_report_messages"("p_reference_number" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_generate_daily_qr"() RETURNS TABLE("qr_id" "uuid", "qr_token" character varying, "expires_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user uuid := auth.uid();
    v_today date;
    v_start timestamptz;
    v_expiry timestamptz;
    v_qr_id uuid;
    v_token varchar;
BEGIN
    IF v_user IS NULL
       OR public.aepm_current_role_id() IS DISTINCT FROM 1
    THEN
        RAISE EXCEPTION 'Admin access required';
    END IF;

    v_today :=
        (now() AT TIME ZONE 'Asia/Kuala_Lumpur')::date;

    v_start :=
        (v_today::timestamp + interval '8 hours')
        AT TIME ZONE 'Asia/Kuala_Lumpur';

    v_expiry :=
        (v_today::timestamp + interval '22 hours')
        AT TIME ZONE 'Asia/Kuala_Lumpur';

    IF now() < v_start OR now() >= v_expiry THEN
        RAISE EXCEPTION 'QR Code is available from 8 AM to 10 PM';
    END IF;

    PERFORM pg_catalog.pg_advisory_xact_lock(782341);

    SELECT q.qr_id, q.qr_token
    INTO v_qr_id, v_token
    FROM public.attendance_qr_code_tbl q
    WHERE q.status = 'Active'
      AND q.created_at >= v_start
      AND q.created_at < v_expiry
      AND q.expires_at > now()
    ORDER BY q.created_at DESC
    LIMIT 1;

    IF v_qr_id IS NOT NULL THEN
        RETURN QUERY
        SELECT v_qr_id, v_token, v_expiry;
        RETURN;
    END IF;

    UPDATE public.attendance_qr_code_tbl
    SET status = 'Expired'
    WHERE status = 'Active';

    v_token := (
        pg_catalog.gen_random_uuid()::text ||
        pg_catalog.gen_random_uuid()::text
    )::varchar;

    INSERT INTO public.attendance_qr_code_tbl (
        qr_token,
        created_by,
        expires_at,
        status
    )
    VALUES (
        v_token,
        v_user,
        v_expiry,
        'Active'
    )
    RETURNING attendance_qr_code_tbl.qr_id
    INTO v_qr_id;

    RETURN QUERY
    SELECT v_qr_id, v_token, v_expiry;
END;
$$;


ALTER FUNCTION "public"."aepm_generate_daily_qr"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_get_anonymous_investigation"("p_report_id" "uuid") RETURNS TABLE("investigation_id" bigint, "report_id" "uuid", "administrator_id" "uuid", "investigation_note" "text", "previous_status" "text", "new_status" "text", "resolution" "text", "created_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    perform public.aepm_anonymous_require_admin();


    return query

    select
        i.investigation_id,
        i.report_id,
        i.administrator_id,
        i.investigation_note,
        i.previous_status::text,
        i.new_status::text,
        i.resolution,
        i.created_at,
        i.updated_at

    from public.investigation_tbl i

    where i.report_id = p_report_id

    order by
        i.created_at desc,
        i.investigation_id desc

    limit 1;

end;
$$;


ALTER FUNCTION "public"."aepm_get_anonymous_investigation"("p_report_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_get_anonymous_report"("p_report_id" "uuid") RETURNS TABLE("report_id" "uuid", "report_category" "text", "subject" "text", "report_description" "text", "evidence_file" "text", "case_status" "text", "resolution" "text", "submitted_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    perform public.aepm_anonymous_require_admin();


    return query

    select
        r.report_id,
        r.report_category::text,
        r.subject::text,
        r.report_description,
        r.evidence_file,
        r.case_status::text,
        r.resolution,
        r.submitted_at,
        r.updated_at

    from public.anonymous_report_tbl r

    where r.report_id = p_report_id

    limit 1;

end;
$$;


ALTER FUNCTION "public"."aepm_get_anonymous_report"("p_report_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_get_available_chat_users"() RETURNS TABLE("user_id" "uuid", "full_name" "text", "employee_id" "text", "role_id" integer, "department" "text", "profile_image" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN

    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    RETURN QUERY
    SELECT
        u.user_id::uuid,
        COALESCE(
            NULLIF(TRIM(u.full_name::text), ''),
            NULLIF(TRIM(u.username::text), ''),
            NULLIF(TRIM(u.email::text), ''),
            'User'
        )::text AS full_name,
        COALESCE(u.employee_id::text, '')::text AS employee_id,
        u.role_id::integer AS role_id,
        COALESCE(u.department::text, '')::text AS department,
        COALESCE(u.profile_image::text, '')::text AS profile_image
    FROM public.user_tbl u
    WHERE u.user_id <> auth.uid()
      AND COALESCE(u.account_status::text, 'Active') = 'Active'
    ORDER BY
        u.role_id,
        COALESCE(
            NULLIF(TRIM(u.full_name::text), ''),
            NULLIF(TRIM(u.username::text), ''),
            NULLIF(TRIM(u.email::text), '')
        );

END;
$$;


ALTER FUNCTION "public"."aepm_get_available_chat_users"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_get_available_team_chat_users"() RETURNS TABLE("user_id" "uuid", "full_name" "text", "employee_id" "text", "role_id" integer, "department" "text", "profile_image" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_current_user_id uuid := auth.uid();
    v_current_role integer;
begin

    if v_current_user_id is null then
        raise exception 'Authentication required';
    end if;


    select u.role_id
    into v_current_role
    from public.user_tbl u
    where u.user_id = v_current_user_id
      and u.account_status = 'Active'
    limit 1;


    if v_current_role is null then
        raise exception 'Current user account is unavailable.';
    end if;


    if v_current_role not in (1, 2) then
        raise exception 'Only Admin or Manager can create a team chat.';
    end if;


    return query
    select
        u.user_id::uuid,

        coalesce(
            nullif(trim(u.full_name::text), ''),
            nullif(trim(u.username::text), ''),
            nullif(trim(u.email::text), ''),
            'User'
        )::text as full_name,

        coalesce(
            u.employee_id::text,
            ''
        )::text as employee_id,

        u.role_id::integer as role_id,

        coalesce(
            u.department::text,
            ''
        )::text as department,

        coalesce(
            u.profile_image::text,
            ''
        )::text as profile_image

    from public.user_tbl u

    where
        u.user_id <> v_current_user_id

        and coalesce(
            u.account_status::text,
            'Active'
        ) = 'Active'

        and (

            -- =========================================
            -- ADMIN
            -- Can select any active user except self
            -- =========================================

            v_current_role = 1


            or


            -- =========================================
            -- MANAGER
            -- Can select:
            -- 1. Admin
            -- 2. Own direct-report employees
            -- =========================================

            (
                v_current_role = 2

                and (

                    u.role_id = 1

                    or

                    (
                        u.role_id = 3
                        and u.manager_id = v_current_user_id
                    )
                )
            )
        )

    order by
        u.role_id,

        coalesce(
            nullif(trim(u.full_name::text), ''),
            nullif(trim(u.username::text), ''),
            nullif(trim(u.email::text), '')
        );

end;
$$;


ALTER FUNCTION "public"."aepm_get_available_team_chat_users"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_get_or_create_private_chat"("p_other_user_id" "uuid") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare

    v_current_user uuid := auth.uid();

    v_private_key text;

    v_conversation_id uuid;

begin

    if v_current_user is null then
        raise exception
            'You must be logged in.';
    end if;


    if p_other_user_id is null then
        raise exception
            'Chat recipient is required.';
    end if;


    if p_other_user_id = v_current_user then
        raise exception
            'You cannot create a private chat with yourself.';
    end if;


    -- Other user must exist and be active
    if not exists (

        select 1

        from public.user_tbl

        where user_id = p_other_user_id

          and account_status = 'Active'

    ) then

        raise exception
            'The selected user is unavailable.';

    end if;


    -- Always generate the same private key
    v_private_key :=

        least(
            v_current_user::text,
            p_other_user_id::text
        )

        || ':'

        ||

        greatest(
            v_current_user::text,
            p_other_user_id::text
        );


    -- Create once, or reuse existing conversation
    insert into public.chat_conversation_tbl (

        conversation_type,

        conversation_name,

        private_key,

        created_by,

        is_active,

        created_at,

        updated_at
    )

    values (

        'PRIVATE',

        null,

        v_private_key,

        v_current_user,

        true,

        now(),

        now()
    )

    on conflict (private_key)

    do update

        set is_active = true

    returning conversation_id
    into v_conversation_id;


    -- Current user
    insert into public.chat_member_tbl (

        conversation_id,

        user_id,

        member_role,

        joined_at,

        is_active
    )

    values (

        v_conversation_id,

        v_current_user,

        'OWNER',

        now(),

        true
    )

    on conflict (
        conversation_id,
        user_id
    )

    do update

        set is_active = true;


    -- Other user
    insert into public.chat_member_tbl (

        conversation_id,

        user_id,

        member_role,

        joined_at,

        is_active
    )

    values (

        v_conversation_id,

        p_other_user_id,

        'MEMBER',

        now(),

        true
    )

    on conflict (
        conversation_id,
        user_id
    )

    do update

        set is_active = true;


    return v_conversation_id;

end;
$$;


ALTER FUNCTION "public"."aepm_get_or_create_private_chat"("p_other_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_init_assignment_deadline"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
BEGIN
    IF NEW.due_date IS NULL THEN
        SELECT t.due_date
        INTO NEW.due_date
        FROM public.task_tbl AS t
        WHERE t.task_id = NEW.task_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'Task does not exist or is not accessible.';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."aepm_init_assignment_deadline"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_is_current_task_member"("p_task_id" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    SET "row_security" TO 'off'
    AS $$
    SELECT auth.uid() IS NOT NULL
       AND EXISTS (
           SELECT 1
           FROM public.task_assignment_tbl a
           WHERE a.task_id = p_task_id
             AND a.employee_id = auth.uid()
       );
$$;


ALTER FUNCTION "public"."aepm_is_current_task_member"("p_task_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_is_task_member"("p_task_id" "uuid", "p_user_id" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
    select exists (
        select 1
        from public.task_assignment_tbl ta
        where ta.task_id = p_task_id
          and ta.employee_id = p_user_id
    )
    or exists (
        select 1
        from public.task_tbl t
        where t.task_id = p_task_id
          and (
              t.assigned_by = p_user_id
              or t.created_by = p_user_id
          )
    );
$$;


ALTER FUNCTION "public"."aepm_is_task_member"("p_task_id" "uuid", "p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_leave_team_chat"("p_conversation_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    if not public.aepm_chat_is_member(
        p_conversation_id,
        auth.uid()
    ) then

        raise exception
            'You are not a member of this conversation.';
    end if;


    if exists (
        select 1
        from public.chat_member_tbl
        where conversation_id = p_conversation_id
          and user_id = auth.uid()
          and member_role = 'OWNER'
          and is_active = true
    ) then

        raise exception
            'The team owner cannot leave the team. Transfer ownership or close the team first.';

    end if;


    update public.chat_member_tbl

    set is_active = false

    where conversation_id =
        p_conversation_id

      and user_id =
        auth.uid();

end;
$$;


ALTER FUNCTION "public"."aepm_leave_team_chat"("p_conversation_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_list_anonymous_reports"("p_status" "text" DEFAULT NULL::"text", "p_category" "text" DEFAULT NULL::"text", "p_start_date" "date" DEFAULT NULL::"date", "p_end_date" "date" DEFAULT NULL::"date", "p_limit" integer DEFAULT 50, "p_offset" integer DEFAULT 0) RETURNS TABLE("report_id" "uuid", "report_category" "text", "subject" "text", "report_description" "text", "evidence_file" "text", "case_status" "text", "resolution" "text", "submitted_at" timestamp with time zone, "updated_at" timestamp with time zone, "total_count" bigint)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    perform public.aepm_anonymous_require_admin();


    if p_limit is null
       or p_limit < 1
       or p_limit > 200 then

        raise exception
            'Page size must be between 1 and 200.';

    end if;


    if p_offset is null
       or p_offset < 0 then

        raise exception
            'Page offset cannot be negative.';

    end if;


    if p_start_date is not null
       and p_end_date is not null
       and p_end_date < p_start_date then

        raise exception
            'Invalid submitted date range.';

    end if;


    return query

    select
        r.report_id,
        r.report_category::text,
        r.subject::text,
        r.report_description,
        r.evidence_file,
        r.case_status::text,
        r.resolution,
        r.submitted_at,
        r.updated_at,
        count(*) over ()

    from public.anonymous_report_tbl r

    where (
        p_status is null
        or btrim(p_status) = ''
        or r.case_status = p_status
    )

    and (
        p_category is null
        or btrim(p_category) = ''
        or lower(r.report_category)
            = lower(btrim(p_category))
    )

    and (
        p_start_date is null
        or r.submitted_at >= p_start_date::timestamptz
    )

    and (
        p_end_date is null
        or r.submitted_at
            < (p_end_date + 1)::timestamptz
    )

    order by
        r.submitted_at desc,
        r.report_id

    limit p_limit
    offset p_offset;

end;
$$;


ALTER FUNCTION "public"."aepm_list_anonymous_reports"("p_status" "text", "p_category" "text", "p_start_date" "date", "p_end_date" "date", "p_limit" integer, "p_offset" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_manager_approve_progress_submission"("p_submission_id" "uuid", "p_review_comment" "text" DEFAULT NULL::"text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_task public.task_tbl%ROWTYPE;
    v_submission public.task_progress_submission_tbl%ROWTYPE;
    v_member public.task_assignment_tbl%ROWTYPE;
    v_task_id uuid;
    v_progress numeric;
    v_total integer;
    v_completed integer;
    v_average numeric;
BEGIN
    IF auth.uid() IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.user_tbl
        WHERE user_id = auth.uid() AND role_id = 2
    ) THEN
        RAISE EXCEPTION 'Only managers can approve progress submissions.';
    END IF;

    SELECT task_id INTO v_task_id
    FROM public.task_progress_submission_tbl
    WHERE submission_id = p_submission_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Progress submission not found.';
    END IF;

    -- Serialize changes for this task before locking the submission/member.
    SELECT * INTO v_task FROM public.task_tbl
    WHERE task_id = v_task_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Task not found.'; END IF;
    IF v_task.task_status IN ('Cancelled', 'Locked') THEN
        RAISE EXCEPTION 'This task cannot accept progress updates.';
    END IF;

    SELECT * INTO v_submission
    FROM public.task_progress_submission_tbl
    WHERE submission_id = p_submission_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Progress submission not found.'; END IF;
    IF v_submission.task_id IS DISTINCT FROM v_task_id THEN
        RAISE EXCEPTION 'Submission changed. Please refresh.';
    END IF;
    IF v_submission.status IS NULL OR v_submission.status NOT IN (
        'Pending Manager Review', 'Needs Manager Review'
    ) THEN
        RAISE EXCEPTION 'This progress submission can no longer be reviewed.';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.user_tbl
        WHERE user_id = v_submission.employee_id AND manager_id = auth.uid()
    ) THEN
        RAISE EXCEPTION 'You are not allowed to review this employee submission.';
    END IF;

    v_progress := v_submission.proposed_progress;
    IF v_progress IS NULL OR v_progress NOT BETWEEN 0 AND 100 THEN
        RAISE EXCEPTION 'Progress must be between 0 and 100.';
    END IF;

    IF v_task.assignment_type = 'TEAM' THEN
        SELECT * INTO v_member FROM public.task_assignment_tbl
        WHERE task_id = v_task_id
          AND employee_id = v_submission.employee_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Employee is not assigned to this team task.'; END IF;
        IF v_member.assignment_status IN ('Rejected', 'Completed') THEN
            RAISE EXCEPTION 'This member assignment cannot accept further progress.';
        END IF;
        IF v_progress <> trunc(v_progress) THEN
            RAISE EXCEPTION 'Team member progress must be a whole percentage.';
        END IF;
        IF v_progress < coalesce(v_member.individual_progress, 0) THEN
            RAISE EXCEPTION 'Submitted progress is older than current verified progress.';
        END IF;

        UPDATE public.task_assignment_tbl SET
            individual_progress = v_progress::integer,
            assignment_status = CASE
                WHEN v_progress = 100 THEN 'Completed'
                WHEN v_progress > 0 THEN 'In Progress'
                ELSE assignment_status END,
            completed_at = CASE WHEN v_progress = 100 THEN now() ELSE NULL END,
            updated_at = now()
        WHERE assignment_id = v_member.assignment_id;

        SELECT count(*),
               count(*) FILTER (WHERE assignment_status = 'Completed'),
               round(avg(individual_progress))
        INTO v_total, v_completed, v_average
        FROM public.task_assignment_tbl WHERE task_id = v_task_id;

        UPDATE public.task_tbl SET
            progress = coalesce(v_average, 0),
            task_status = CASE
                WHEN v_total > 0 AND v_total = v_completed THEN 'Completed'
                WHEN v_average > 0 THEN 'In Progress'
                ELSE task_status END,
            completion_date = CASE
                WHEN v_total > 0 AND v_total = v_completed THEN now()
                ELSE NULL END,
            updated_at = now()
        WHERE task_id = v_task_id;
    ELSE
        IF v_task.assigned_employee_id IS DISTINCT FROM v_submission.employee_id THEN
            RAISE EXCEPTION 'Employee is not assigned to this task.';
        END IF;
        IF v_progress < coalesce(v_task.progress, 0) THEN
            RAISE EXCEPTION 'Submitted progress is older than current verified progress.';
        END IF;
        UPDATE public.task_tbl SET
            progress = v_progress,
            task_status = CASE
                WHEN v_progress = 100 THEN 'Completed'
                WHEN v_progress > 0 THEN 'In Progress'
                ELSE task_status END,
            completion_date = CASE
                WHEN v_progress = 100 THEN coalesce(completion_date, now())
                ELSE NULL END,
            updated_at = now()
        WHERE task_id = v_task_id;
    END IF;

    INSERT INTO public.task_progress_tbl (
        task_id, employee_id, progress_percentage, progress_note
    ) VALUES (
        v_task_id, v_submission.employee_id, v_progress, v_submission.progress_note
    );

    UPDATE public.task_progress_submission_tbl SET
        status = 'Approved', verification_method = 'MANAGER',
        reviewed_by = auth.uid(),
        review_comment = nullif(btrim(p_review_comment), ''),
        reviewed_at = now()
    WHERE submission_id = p_submission_id;
END;
$$;


ALTER FUNCTION "public"."aepm_manager_approve_progress_submission"("p_submission_id" "uuid", "p_review_comment" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_mark_chat_read"("p_conversation_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$

begin

    if not public.aepm_chat_is_member(
        p_conversation_id,
        auth.uid()
    ) then

        raise exception
            'You are not a member of this conversation.';

    end if;


    update public.chat_member_tbl

    set last_read_at = now()

    where conversation_id =
        p_conversation_id

      and user_id =
        auth.uid();

end;
$$;


ALTER FUNCTION "public"."aepm_mark_chat_read"("p_conversation_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_member_deadline_rows"() RETURNS TABLE("task_id" "uuid", "task_title" "text", "assigned_employee_id" "uuid", "assigned_by" "uuid", "due_date" timestamp with time zone, "completion_date" timestamp with time zone, "task_status" "text", "assignment_id" "uuid", "employee_label" "text")
    LANGUAGE "sql"
    SET "search_path" TO ''
    AS $$
    SELECT t.task_id, t.task_title::text,
           CASE WHEN t.assignment_type = 'TEAM' THEN a.employee_id
                ELSE t.assigned_employee_id END,
           t.assigned_by,
           CASE WHEN t.assignment_type = 'TEAM' THEN a.due_date
                ELSE t.due_date END,
           CASE WHEN t.assignment_type = 'TEAM' THEN a.completed_at
                ELSE t.completion_date END,
           CASE WHEN t.assignment_type = 'TEAM' THEN a.assignment_status::text
                ELSE t.task_status::text END,
           a.assignment_id,
           coalesce(u.employee_id::text, u.user_id::text)
    FROM public.task_tbl t
    LEFT JOIN public.task_assignment_tbl a
      ON t.assignment_type = 'TEAM' AND a.task_id = t.task_id
    JOIN public.user_tbl u ON u.user_id =
       CASE WHEN t.assignment_type = 'TEAM' THEN a.employee_id
            ELSE t.assigned_employee_id END
    WHERE lower(coalesce(t.task_status, '')) NOT IN ('cancelled', 'canceled');
$$;


ALTER FUNCTION "public"."aepm_member_deadline_rows"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_notify_employee_progress_result"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_task_title text;
    v_title text;
    v_message text;
    v_notification_type text;
    v_event_key text;
begin

    -- --------------------------------------------------------
    -- Only process when status actually changes
    -- --------------------------------------------------------
    if old.status is not distinct from new.status then
        return new;
    end if;


    -- --------------------------------------------------------
    -- Only these final/review-result statuses notify employee
    -- --------------------------------------------------------
    if new.status not in (
        'Approved',
        'Rejected',
        'Revision Required',
        'System Approved'
    ) then
        return new;
    end if;


    -- --------------------------------------------------------
    -- Get task title
    -- --------------------------------------------------------
    select task_title
    into v_task_title
    from public.task_tbl
    where task_id = new.task_id
    limit 1;


    v_task_title :=
        coalesce(
            nullif(trim(v_task_title), ''),
            'Task'
        );


    -- ========================================================
    -- MANAGER APPROVED
    -- ========================================================
    if new.status = 'Approved' then

        v_title :=
            'Progress Approved';

        v_notification_type :=
            'PROGRESS_APPROVED';

        v_message :=
            'Your '
            || new.proposed_progress
            || '% progress submission for "'
            || v_task_title
            || '" has been approved by your manager.';

        if new.review_comment is not null
           and trim(new.review_comment) <> '' then

            v_message :=
                v_message
                || ' Manager Comment: '
                || trim(new.review_comment);

        end if;


    -- ========================================================
    -- MANAGER REJECTED
    -- ========================================================
    elsif new.status = 'Rejected' then

        v_title :=
            'Progress Rejected';

        v_notification_type :=
            'PROGRESS_REJECTED';

        v_message :=
            'Your '
            || new.proposed_progress
            || '% progress submission for "'
            || v_task_title
            || '" was rejected.';

        if new.review_comment is not null
           and trim(new.review_comment) <> '' then

            v_message :=
                v_message
                || ' Reason: '
                || trim(new.review_comment);

        end if;


    -- ========================================================
    -- MANAGER REQUEST REVISION
    -- ========================================================
    elsif new.status = 'Revision Required' then

        v_title :=
            'Progress Revision Required';

        v_notification_type :=
            'PROGRESS_REVISION_REQUIRED';

        v_message :=
            'Your '
            || new.proposed_progress
            || '% progress submission for "'
            || v_task_title
            || '" requires revision.';

        if new.review_comment is not null
           and trim(new.review_comment) <> '' then

            v_message :=
                v_message
                || ' Manager Instruction: '
                || trim(new.review_comment);

        end if;


    -- ========================================================
    -- SYSTEM AUTO APPROVED
    -- ========================================================
    elsif new.status = 'System Approved' then

        v_title :=
            'Progress Automatically Verified';

        v_notification_type :=
            'PROGRESS_SYSTEM_APPROVED';

        v_message :=
            'Your progress submission for "'
            || v_task_title
            || '" was automatically verified by the system.';

        if new.system_reason is not null
           and trim(new.system_reason) <> '' then

            v_message :=
                v_message
                || ' Verification Result: '
                || trim(new.system_reason);

        end if;

    end if;


    -- --------------------------------------------------------
    -- Unique event key
    -- --------------------------------------------------------
    v_event_key :=
        'progress_result:'
        || new.submission_id::text
        || ':'
        || lower(replace(new.status, ' ', '_'));


    -- --------------------------------------------------------
    -- Prevent duplicate notifications
    -- --------------------------------------------------------
    if not exists (
        select 1
        from public.notification_tbl
        where event_key = v_event_key
    ) then

        insert into public.notification_tbl (
            recipient_id,
            title,
            message,
            notification_type,
            related_task_id,
            related_progress_submission_id,
            event_key,
            is_read,
            created_at
        )
        values (
            new.employee_id,
            v_title,
            v_message,
            v_notification_type,
            new.task_id,
            new.submission_id,
            v_event_key,
            false,
            now()
        );

    end if;


    return new;
end;
$$;


ALTER FUNCTION "public"."aepm_notify_employee_progress_result"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_notify_manager_progress_resubmission"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_manager_id uuid;
    v_task_title text;
    v_employee_name text;
    v_event_key text;
begin

    -- Only revision resubmission
    if old.status is distinct from 'Revision Required'
       or new.status is distinct from 'Pending Manager Review' then
        return new;
    end if;


    -- Manager
    select manager_id
    into v_manager_id
    from public.user_tbl
    where user_id = new.employee_id
    limit 1;


    if v_manager_id is null then
        return new;
    end if;


    -- Task title
    select task_title
    into v_task_title
    from public.task_tbl
    where task_id = new.task_id
    limit 1;


    -- Employee display name
    select coalesce(
        nullif(username, ''),
        nullif(employee_id, ''),
        email,
        'Employee'
    )
    into v_employee_name
    from public.user_tbl
    where user_id = new.employee_id
    limit 1;


    v_event_key :=
        'progress_resubmission:'
        || new.submission_id::text
        || ':'
        || extract(epoch from coalesce(new.submitted_at, now()))::bigint;


    insert into public.notification_tbl (
        recipient_id,
        title,
        message,
        notification_type,
        related_task_id,
        related_progress_submission_id,
        event_key,
        is_read,
        created_at
    )
    values (
        v_manager_id,

        'Progress Revision Resubmitted',

        coalesce(v_employee_name, 'Employee')
        || ' resubmitted '
        || new.proposed_progress
        || '% progress for "'
        || coalesce(v_task_title, 'Task')
        || '" with revised evidence. Please review the updated submission.',

        'PROGRESS_VERIFICATION',

        new.task_id,

        new.submission_id,

        v_event_key,

        false,

        now()
    );


    return new;
end;
$$;


ALTER FUNCTION "public"."aepm_notify_manager_progress_resubmission"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_notify_manager_progress_submission"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare
    v_manager_id uuid;
    v_task_title text;
    v_employee_name text;
    v_event_key text;
begin

    -- Get employee's manager
    select u.manager_id
    into v_manager_id
    from public.user_tbl u
    where u.user_id = new.employee_id
    limit 1;


    -- No manager assigned
    if v_manager_id is null then
        return new;
    end if;


    -- Get task title
    select t.task_title
    into v_task_title
    from public.task_tbl t
    where t.task_id = new.task_id
    limit 1;


    -- Get employee display name
    select coalesce(
        nullif(u.username, ''),
        nullif(u.employee_id, ''),
        u.email,
        'Employee'
    )
    into v_employee_name
    from public.user_tbl u
    where u.user_id = new.employee_id
    limit 1;


    v_event_key :=
        'progress_verification:' || new.submission_id::text;


    -- Prevent duplicate notification
    if not exists (
        select 1
        from public.notification_tbl n
        where n.event_key = v_event_key
    ) then

        insert into public.notification_tbl (
            recipient_id,
            title,
            message,
            notification_type,
            related_task_id,
            related_progress_submission_id,
            related_escalation_id,
            event_key,
            is_read
        )
        values (
            v_manager_id,

            'Progress Verification Required',

            coalesce(v_employee_name, 'Employee')
            || ' submitted '
            || new.proposed_progress
            || '% progress for "'
            || coalesce(v_task_title, 'Task')
            || '". Review the progress note and supporting evidence.',

            'PROGRESS_VERIFICATION',

            new.task_id,

            new.submission_id,

            null,

            v_event_key,

            false
        );

    end if;


    return new;

end;
$$;


ALTER FUNCTION "public"."aepm_notify_manager_progress_submission"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_recalculate_team_task_progress"("p_task_id" "uuid") RETURNS integer
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_progress integer;
    v_completed integer;
    v_total integer;
begin

    select
        coalesce(round(avg(individual_progress))::integer, 0),
        count(*) filter (
            where assignment_status = 'Completed'
        ),
        count(*)
    into
        v_progress,
        v_completed,
        v_total
    from public.task_assignment_tbl
    where task_id = p_task_id;

    update public.task_tbl
    set
        progress = v_progress,

        task_status =
            case
                when v_total > 0
                     and v_completed = v_total
                    then 'Completed'

                when v_progress > 0
                    then 'In Progress'

                else task_status
            end,

        completion_date =
            case
                when v_total > 0
                     and v_completed = v_total
                    then coalesce(completion_date, now())
                else completion_date
            end,

        updated_at = now()

    where task_id = p_task_id;

    return v_progress;

end;
$$;


ALTER FUNCTION "public"."aepm_recalculate_team_task_progress"("p_task_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_remove_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_current_user uuid := auth.uid();
begin

    if v_current_user is null then
        raise exception 'You must be logged in.';
    end if;

    if not exists (
        select 1
        from public.chat_member_tbl
        where conversation_id = p_conversation_id
          and user_id = v_current_user
          and member_role = 'OWNER'
          and is_active = true
    ) then
        raise exception 'Only the team owner can remove members.';
    end if;

    if p_user_id = v_current_user then
        raise exception 'The team owner cannot remove themselves.';
    end if;

    update public.chat_member_tbl
    set is_active = false
    where conversation_id = p_conversation_id
      and user_id = p_user_id
      and member_role <> 'OWNER';

    update public.chat_conversation_tbl
    set updated_at = now()
    where conversation_id = p_conversation_id;

end;
$$;


ALTER FUNCTION "public"."aepm_remove_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_rename_team_chat"("p_conversation_id" "uuid", "p_team_name" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    if p_team_name is null
       or length(trim(p_team_name)) < 3 then

        raise exception
            'Team name must contain at least 3 characters.';
    end if;


    if not exists (
        select 1
        from public.chat_member_tbl
        where conversation_id = p_conversation_id
          and user_id = auth.uid()
          and member_role = 'OWNER'
          and is_active = true
    ) then

        raise exception
            'Only the team owner can rename this chat.';

    end if;


    update public.chat_conversation_tbl

    set
        conversation_name =
            trim(p_team_name),

        updated_at =
            now()

    where conversation_id =
        p_conversation_id

      and conversation_type =
        'TEAM';

end;
$$;


ALTER FUNCTION "public"."aepm_rename_team_chat"("p_conversation_id" "uuid", "p_team_name" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_resubmit_progress_revision"("p_submission_id" "uuid", "p_proposed_progress" numeric, "p_progress_note" "text", "p_verification_deadline" timestamp with time zone) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_employee_id uuid;
    v_status text;
begin

    -- Get current submission
    select
        employee_id,
        status
    into
        v_employee_id,
        v_status
    from public.task_progress_submission_tbl
    where submission_id = p_submission_id;

    if not found then
        raise exception 'Progress submission not found.';
    end if;


    -- Employee can only resubmit own submission
    if v_employee_id <> auth.uid() then
        raise exception 'You are not allowed to revise this progress submission.';
    end if;


    -- Only Revision Required can be resubmitted
    if v_status <> 'Revision Required' then
        raise exception
            'Only a Revision Required submission can be resubmitted.';
    end if;


    -- Validate progress
    if p_proposed_progress < 0
       or p_proposed_progress > 100 then

        raise exception
            'Progress must be between 0 and 100.';
    end if;


    -- Validate note
    if p_progress_note is null
       or length(trim(p_progress_note)) < 20 then

        raise exception
            'Please provide a detailed progress note.';
    end if;


    -- Resubmit same submission
    update public.task_progress_submission_tbl
    set
        proposed_progress = p_proposed_progress,
        progress_note = trim(p_progress_note),

        status = 'Pending Manager Review',

        submitted_at = now(),
        verification_deadline = p_verification_deadline,

        verification_method = null,
        system_confidence = null,
        system_reason = null,

        reviewed_by = null,
        review_comment = null,
        reviewed_at = null

    where submission_id = p_submission_id;
end;
$$;


ALTER FUNCTION "public"."aepm_resubmit_progress_revision"("p_submission_id" "uuid", "p_proposed_progress" numeric, "p_progress_note" "text", "p_verification_deadline" timestamp with time zone) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_save_anonymous_investigation"("p_report_id" "uuid", "p_investigation_note" "text" DEFAULT NULL::"text", "p_new_status" "text" DEFAULT NULL::"text", "p_resolution" "text" DEFAULT NULL::"text") RETURNS TABLE("investigation_id" bigint, "report_id" "uuid", "previous_status" "text", "new_status" "text", "resolution" "text", "created_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_old_status text;
    v_new_status text;
    v_resolution text;
    v_investigation_id bigint;
begin

    perform public.aepm_anonymous_require_admin();


    select r.case_status
    into v_old_status
    from public.anonymous_report_tbl r
    where r.report_id = p_report_id
    for update;


    if v_old_status is null then

        raise exception
            'Anonymous report was not found.';

    end if;


    v_new_status :=
        coalesce(
            nullif(
                btrim(p_new_status),
                ''
            ),
            v_old_status
        );


    if v_new_status not in (
        'Submitted',
        'Under Review',
        'Under Investigation',
        'Resolved',
        'Closed'
    ) then

        raise exception
            'Invalid anonymous report status.';

    end if;


    if not public.aepm_anonymous_valid_transition(
        v_old_status,
        v_new_status
    ) then

        raise exception
            'Invalid case status transition: % -> %.',
            v_old_status,
            v_new_status;

    end if;


    v_resolution :=
        nullif(
            btrim(
                coalesce(
                    p_resolution,
                    ''
                )
            ),
            ''
        );


    if v_new_status = 'Resolved'
       and v_resolution is null then

        select r.resolution
        into v_resolution
        from public.anonymous_report_tbl r
        where r.report_id = p_report_id;


        if v_resolution is null
           or btrim(v_resolution) = '' then

            raise exception
                'A resolution is required before marking report as Resolved.';

        end if;

    end if;


    if v_new_status = 'Closed'
       and v_resolution is null then

        select r.resolution
        into v_resolution
        from public.anonymous_report_tbl r
        where r.report_id = p_report_id;

    end if;


    insert into public.investigation_tbl (
        report_id,
        administrator_id,
        investigation_note,
        previous_status,
        new_status,
        resolution
    )
    values (
        p_report_id,
        auth.uid(),

        nullif(
            btrim(
                coalesce(
                    p_investigation_note,
                    ''
                )
            ),
            ''
        ),

        v_old_status,
        v_new_status,
        v_resolution
    )
    returning investigation_tbl.investigation_id
    into v_investigation_id;


    update public.anonymous_report_tbl as target_report
    set
        case_status = v_new_status,

        resolution =
            case

                when v_new_status in (
                    'Resolved',
                    'Closed'
                )
                then coalesce(
                    v_resolution,
                    target_report.resolution
                )

                else target_report.resolution

            end

    where target_report.report_id = p_report_id;


    return query

    select
        i.investigation_id,
        i.report_id,
        i.previous_status::text,
        i.new_status::text,
        i.resolution,
        i.created_at,
        i.updated_at

    from public.investigation_tbl i

    where i.investigation_id =
        v_investigation_id;

end;
$$;


ALTER FUNCTION "public"."aepm_save_anonymous_investigation"("p_report_id" "uuid", "p_investigation_note" "text", "p_new_status" "text", "p_resolution" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_save_chat_attachment"("p_message_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$

declare

    v_user_id uuid := auth.uid();

    v_conversation_id uuid;

    v_attachment_id uuid;

begin

    if v_user_id is null then

        raise exception
            'You must be logged in.';

    end if;


    if p_file_name is null
       or trim(p_file_name) = '' then

        raise exception
            'File name is required.';

    end if;


    if p_file_path is null
       or trim(p_file_path) = '' then

        raise exception
            'File path is required.';

    end if;


    if p_file_size is not null
       and (
            p_file_size <= 0
            or p_file_size > 10485760
       ) then

        raise exception
            'Attachment must be between 1 byte and 10 MB.';
    end if;


    select m.conversation_id

    into v_conversation_id

    from public.chat_message_tbl m

    where m.message_id =
          p_message_id

      and m.sender_id =
          v_user_id

    limit 1;


    if v_conversation_id is null then

        raise exception
            'You cannot add an attachment to this message.';

    end if;


    if not public.aepm_chat_is_member(
        v_conversation_id,
        v_user_id
    ) then

        raise exception
            'You are not a member of this conversation.';

    end if;


    -- Confirm Storage path matches the real message
    if public.aepm_chat_storage_user_id(
            p_file_path
       ) is distinct from v_user_id
    then

        raise exception
            'Invalid attachment owner path.';

    end if;


    if public.aepm_chat_storage_conversation_id(
            p_file_path
       ) is distinct from v_conversation_id
    then

        raise exception
            'Invalid attachment conversation path.';

    end if;


    if public.aepm_chat_storage_message_id(
            p_file_path
       ) is distinct from p_message_id
    then

        raise exception
            'Invalid attachment message path.';

    end if;


    insert into public.chat_attachment_tbl (

        message_id,

        file_name,

        file_path,

        file_type,

        file_size,

        uploaded_by,

        uploaded_at
    )

    values (

        p_message_id,

        trim(p_file_name),

        trim(p_file_path),

        p_file_type,

        p_file_size,

        v_user_id,

        now()
    )

    returning attachment_id
    into v_attachment_id;


    return v_attachment_id;

end;
$$;


ALTER FUNCTION "public"."aepm_save_chat_attachment"("p_message_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_save_progress_evidence"("p_submission_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
declare
    v_evidence_id uuid;
begin

    if auth.uid() is null then
        raise exception 'Authentication required';
    end if;

    -- Employee can only attach evidence to own submission
    if not exists (
        select 1
        from public.task_progress_submission_tbl s
        where s.submission_id = p_submission_id
          and s.employee_id = auth.uid()
    ) then
        raise exception 'You do not own this progress submission';
    end if;

    if p_file_name is null or length(trim(p_file_name)) = 0 then
        raise exception 'File name is required';
    end if;

    if p_file_path is null or length(trim(p_file_path)) = 0 then
        raise exception 'File path is required';
    end if;

    insert into public.task_progress_evidence_tbl (
        submission_id,
        file_name,
        file_path,
        file_type,
        file_size,
        uploaded_by
    )
    values (
        p_submission_id,
        trim(p_file_name),
        trim(p_file_path),
        p_file_type,
        p_file_size,
        auth.uid()
    )
    returning evidence_id
    into v_evidence_id;

    return v_evidence_id;
end;
$$;


ALTER FUNCTION "public"."aepm_save_progress_evidence"("p_submission_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_scan_attendance"("p_qr_token" "text") RETURNS TABLE("action_type" "text", "attendance_id" bigint, "attendance_status" character varying, "check_in_time" timestamp with time zone, "check_out_time" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user uuid := auth.uid();
    v_now timestamptz := now();

    v_today date;
    v_local_time time;
    v_day text;

    v_qr_id uuid;

    v_existing public.attendance_record_tbl%ROWTYPE;
    v_result public.attendance_record_tbl%ROWTYPE;

    v_start time;
    v_grace integer;
    v_working boolean;
    v_status varchar;
    v_holiday boolean;

BEGIN

    -- =====================================================
    -- 1. AUTHENTICATION
    -- =====================================================

    IF v_user IS NULL
       OR public.aepm_current_role_id() NOT IN (1, 2, 3)
    THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;


    -- =====================================================
    -- 2. VALIDATE QR TOKEN
    -- =====================================================

    IF p_qr_token IS NULL
       OR pg_catalog.btrim(p_qr_token) = ''
    THEN
        RAISE EXCEPTION 'QR token is required';
    END IF;


    -- =====================================================
    -- 3. MALAYSIA DATE AND TIME
    -- =====================================================

    v_today := (
        v_now AT TIME ZONE 'Asia/Kuala_Lumpur'
    )::date;

    v_local_time := (
        v_now AT TIME ZONE 'Asia/Kuala_Lumpur'
    )::time;

    v_day := pg_catalog.btrim(
        to_char(
            v_now AT TIME ZONE 'Asia/Kuala_Lumpur',
            'FMDay'
        )
    );


    -- =====================================================
    -- 4. QR SCANNING HOURS
    -- 8:00 AM - BEFORE 10:00 PM
    -- =====================================================

    IF v_local_time < TIME '08:00'
       OR v_local_time >= TIME '22:00'
    THEN
        RAISE EXCEPTION
            'QR scanning is available from 8 AM to 10 PM';
    END IF;


    -- =====================================================
    -- 5. VALIDATE ACTIVE QR CODE
    -- =====================================================

    SELECT q.qr_id
    INTO v_qr_id
    FROM public.attendance_qr_code_tbl q
    WHERE q.qr_token = p_qr_token
      AND q.status = 'Active'
      AND q.expires_at > v_now
      AND (
          q.created_at AT TIME ZONE 'Asia/Kuala_Lumpur'
      )::date = v_today
      AND (
          q.created_at AT TIME ZONE 'Asia/Kuala_Lumpur'
      )::time >= TIME '08:00'
    LIMIT 1;


    IF v_qr_id IS NULL THEN
        RAISE EXCEPTION 'Invalid or expired QR Code';
    END IF;


    -- =====================================================
    -- 6. PREVENT SIMULTANEOUS SCANS
    -- =====================================================

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(
            v_user::text,
            2718
        )
    );


    -- =====================================================
    -- 7. FIND EXISTING ATTENDANCE RECORD
    -- =====================================================

    SELECT *
    INTO v_existing
    FROM public.attendance_record_tbl ar
    WHERE ar.employee_id = v_user
      AND ar.attendance_date = v_today
    FOR UPDATE;


    -- =====================================================
    -- 8. SECOND SCAN = CHECK OUT
    -- =====================================================

    IF FOUND THEN

        IF v_existing.check_out_time IS NOT NULL THEN
            RAISE EXCEPTION
                'Already checked out today';
        END IF;


        IF v_existing.check_in_time IS NULL THEN
            RAISE EXCEPTION
                'No check-in record found';
        END IF;


        UPDATE public.attendance_record_tbl ar
        SET
            check_out_time = v_now,

            overtime_minutes = GREATEST(
                0,
                FLOOR(
                    EXTRACT(
                        EPOCH FROM (
                            v_now - v_existing.check_in_time
                        )
                    ) / 60
                )::integer - 510
            )

        WHERE ar.attendance_id =
              v_existing.attendance_id

        RETURNING *
        INTO v_result;


        RETURN QUERY
        SELECT
            'CHECK_OUT'::text,
            v_result.attendance_id,
            v_result.attendance_status,
            v_result.check_in_time,
            v_result.check_out_time;

        RETURN;

    END IF;


    -- =====================================================
    -- 9. FIRST SCAN = CHECK IN
    -- VALIDATE WORKING DAY
    -- =====================================================

    SELECT
        wh.start_time,
        wh.grace_period_minutes,
        wh.is_working_day

    INTO
        v_start,
        v_grace,
        v_working

    FROM public.working_hours_tbl wh

    WHERE lower(wh.day_of_week) =
          lower(v_day)

    LIMIT 1;


    IF NOT FOUND
       OR NOT coalesce(v_working, false)
       OR v_start IS NULL
    THEN
        RAISE EXCEPTION
            'Today is not a configured working day';
    END IF;


    -- =====================================================
    -- 10. CHECK COMPANY HOLIDAYS
    -- =====================================================

    SELECT EXISTS (
        SELECT 1
        FROM public.holiday_tbl h
        WHERE h.is_non_working_day = true
          AND v_today BETWEEN
              h.start_date AND h.end_date
    )
    INTO v_holiday;


    IF v_holiday THEN
        RAISE EXCEPTION
            'Check-in is unavailable on a holiday';
    END IF;


    -- =====================================================
    -- 11. DETERMINE ON TIME / LATE
    -- =====================================================

    IF v_local_time <= (
        v_start + make_interval(
            mins => coalesce(v_grace, 0)
        )
    )::time
    THEN

        v_status := 'On Time';

    ELSE

        v_status := 'Late';

    END IF;


    -- =====================================================
    -- 12. INSERT CHECK-IN RECORD
    -- =====================================================

    INSERT INTO public.attendance_record_tbl (
        employee_id,
        qr_id,
        attendance_date,
        check_in_time,
        attendance_status,
        overtime_minutes
    )
    VALUES (
        v_user,
        v_qr_id,
        v_today,
        v_now,
        v_status,
        0
    )
    RETURNING *
    INTO v_result;


    -- =====================================================
    -- 13. RETURN RESULT
    -- =====================================================

    RETURN QUERY
    SELECT
        'CHECK_IN'::text,
        v_result.attendance_id,
        v_result.attendance_status,
        v_result.check_in_time,
        v_result.check_out_time;

END;
$$;


ALTER FUNCTION "public"."aepm_scan_attendance"("p_qr_token" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_send_admin_report_message"("p_report_id" "uuid", "p_message_text" "text") RETURNS TABLE("message_id" bigint, "sender_type" "text", "message_text" "text", "sent_at" timestamp with time zone, "is_read" boolean)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_message_id bigint;
begin

    perform public.aepm_anonymous_require_admin();


    if p_message_text is null
       or btrim(p_message_text) = '' then

        raise exception
            'Message cannot be empty.';

    end if;


    if not exists (
        select 1
        from public.anonymous_report_tbl
        where report_id = p_report_id
    ) then

        raise exception
            'Anonymous report was not found.';

    end if;


    insert into public.anonymous_message_tbl (
        report_id,
        sender_type,
        sender_admin_id,
        message_text,
        is_read
    )
    values (
        p_report_id,
        'Administrator',
        auth.uid(),
        btrim(p_message_text),
        false
    )
    returning anonymous_message_tbl.message_id
    into v_message_id;


    return query

    select
        m.message_id,
        m.sender_type::text,
        m.message_text,
        m.sent_at,
        m.is_read

    from public.anonymous_message_tbl m

    where m.message_id = v_message_id;

end;
$$;


ALTER FUNCTION "public"."aepm_send_admin_report_message"("p_report_id" "uuid", "p_message_text" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_send_chat_message"("p_conversation_id" "uuid", "p_message_text" "text", "p_message_type" character varying DEFAULT 'TEXT'::character varying) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$

declare

    v_sender_id uuid := auth.uid();

    v_message_id uuid;

begin

    if v_sender_id is null then

        raise exception
            'You must be logged in.';

    end if;


    -- User must belong to conversation
    if not public.aepm_chat_is_member(
        p_conversation_id,
        v_sender_id
    ) then

        raise exception
            'You are not a member of this conversation.';

    end if;


    if p_message_type not in (
        'TEXT',
        'FILE',
        'SYSTEM'
    ) then

        raise exception
            'Invalid message type.';

    end if;


    if p_message_type = 'TEXT'
       and (
            p_message_text is null
            or length(trim(p_message_text)) = 0
       )
    then

        raise exception
            'Message cannot be empty.';

    end if;


    insert into public.chat_message_tbl (

        conversation_id,

        sender_id,

        message_text,

        message_type,

        created_at
    )

    values (

        p_conversation_id,

        v_sender_id,

        case

            when p_message_text is null
                then null

            else trim(
                p_message_text
            )

        end,

        p_message_type,

        now()
    )

    returning message_id
    into v_message_id;


    update public.chat_conversation_tbl

    set updated_at = now()

    where conversation_id =
        p_conversation_id;


    return v_message_id;

end;
$$;


ALTER FUNCTION "public"."aepm_send_chat_message"("p_conversation_id" "uuid", "p_message_text" "text", "p_message_type" character varying) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_send_employee_report_message"("p_reference_number" "text", "p_message_text" "text") RETURNS TABLE("message_id" bigint, "sender_type" "text", "message_text" "text", "sent_at" timestamp with time zone, "is_read" boolean)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_hash text;
    v_report_id uuid;
    v_message_id bigint;
begin

    perform public.aepm_anonymous_require_employee();


    if p_message_text is null
       or btrim(p_message_text) = '' then

        raise exception
            'Message cannot be empty.';

    end if;


    v_hash :=
        public.aepm_anonymous_reference_hash(
            p_reference_number
        );


    if v_hash is null then

        raise exception
            'Invalid report reference.';

    end if;


    select r.report_id
    into v_report_id
    from public.anonymous_report_tbl r
    where r.reference_hash = v_hash
    limit 1;


    if v_report_id is null then

        raise exception
            'Anonymous report was not found.';

    end if;


    insert into public.anonymous_message_tbl (
        report_id,
        sender_type,
        sender_admin_id,
        message_text,
        is_read
    )
    values (
        v_report_id,
        'Anonymous Reporter',
        null,
        btrim(p_message_text),
        false
    )
    returning anonymous_message_tbl.message_id
    into v_message_id;


    return query

    select
        m.message_id,
        m.sender_type::text,
        m.message_text,
        m.sent_at,
        m.is_read

    from public.anonymous_message_tbl m

    where m.message_id = v_message_id;

end;
$$;


ALTER FUNCTION "public"."aepm_send_employee_report_message"("p_reference_number" "text", "p_message_text" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_set_my_team_task_status"("p_task_id" "uuid", "p_status" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user uuid := auth.uid();
    v_task public.task_tbl%ROWTYPE;
    v_member public.task_assignment_tbl%ROWTYPE;
BEGIN
    IF v_user IS NULL OR NOT EXISTS (
        SELECT 1
        FROM public.user_tbl u
        WHERE u.user_id = v_user
          AND u.role_id = 3
          AND u.account_status = 'Active'
    ) THEN
        RAISE EXCEPTION 'An active employee account is required'
            USING ERRCODE = '42501';
    END IF;

    IF p_status IS NULL
       OR p_status NOT IN ('Accepted', 'In Progress') THEN
        RAISE EXCEPTION 'Only Accept and Start are supported';
    END IF;

    SELECT t.*
    INTO v_task
    FROM public.task_tbl t
    WHERE t.task_id = p_task_id
    FOR UPDATE;

    IF NOT FOUND
       OR v_task.assignment_type IS DISTINCT FROM 'TEAM' THEN
        RAISE EXCEPTION 'Team task not found';
    END IF;

    IF v_task.task_status IN ('Cancelled', 'Completed', 'Locked') THEN
        RAISE EXCEPTION 'Task is closed or locked';
    END IF;

    SELECT a.*
    INTO v_member
    FROM public.task_assignment_tbl a
    WHERE a.task_id = p_task_id
      AND a.employee_id = v_user
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not assigned to this task'
            USING ERRCODE = '42501';
    END IF;

    -- Repeated requests for the same status are harmless.
    IF v_member.assignment_status = p_status THEN
        RETURN;
    END IF;

    IF v_member.completed_at IS NOT NULL
       OR (
           p_status = 'Accepted'
           AND v_member.assignment_status <> 'Pending'
       )
       OR (
           p_status = 'In Progress'
           AND v_member.assignment_status <> 'Accepted'
       ) THEN
        RAISE EXCEPTION
            'Refresh the task: this action is not available for its current status';
    END IF;

    -- Update only the authenticated employee's assignment.
    UPDATE public.task_assignment_tbl a
    SET assignment_status = p_status,
        accepted_at = coalesce(a.accepted_at, now()),
        updated_at = now()
    WHERE a.assignment_id = v_member.assignment_id;

    -- Shared status indicates work has started.
    -- Other members' statuses and deadlines remain unchanged.
    IF p_status = 'In Progress' THEN
        UPDATE public.task_tbl t
        SET task_status = 'In Progress',
            updated_at = now()
        WHERE t.task_id = p_task_id
          AND t.task_status IN ('Pending', 'Accepted');
    END IF;
END;
$$;


ALTER FUNCTION "public"."aepm_set_my_team_task_status"("p_task_id" "uuid", "p_status" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_submit_anonymous_report"("p_report_category" "text", "p_subject" "text", "p_report_description" "text", "p_evidence_file" "text" DEFAULT NULL::"text") RETURNS TABLE("report_id" "uuid", "reference_number" "text", "report_category" "text", "subject" "text", "report_description" "text", "evidence_file" "text", "case_status" "text", "submitted_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_reference text;
    v_hash text;
    v_report_id uuid;
begin

    perform public.aepm_anonymous_require_employee();


    if p_report_category is null
       or btrim(p_report_category) = '' then

        raise exception
            'Report category is required.';

    end if;


    if p_subject is null
       or btrim(p_subject) = '' then

        raise exception
            'Report subject is required.';

    end if;


    if p_report_description is null
       or btrim(p_report_description) = '' then

        raise exception
            'Report description is required.';

    end if;


    if length(btrim(p_report_category)) > 100 then

        raise exception
            'Report category must not exceed 100 characters.';

    end if;


    if length(btrim(p_subject)) > 200 then

        raise exception
            'Report subject must not exceed 200 characters.';

    end if;


    -- UUID + UUID gives a long non-guessable reference.

    v_reference :=
        replace(
            gen_random_uuid()::text
            || gen_random_uuid()::text,
            '-',
            ''
        );


    -- Keep within varchar(50)-compatible reference length.

    v_reference :=
        substring(
            v_reference
            from 1
            for 48
        );


    v_hash :=
        public.aepm_anonymous_reference_hash(
            v_reference
        );


    insert into public.anonymous_report_tbl (
        reference_hash,
        report_category,
        subject,
        report_description,
        evidence_file,
        case_status
    )
    values (
        v_hash,
        btrim(p_report_category),
        btrim(p_subject),
        btrim(p_report_description),

        nullif(
            btrim(
                coalesce(
                    p_evidence_file,
                    ''
                )
            ),
            ''
        ),

        'Submitted'
    )
    returning anonymous_report_tbl.report_id
    into v_report_id;


    return query

    select
        r.report_id,
        v_reference,
        r.report_category::text,
        r.subject::text,
        r.report_description,
        r.evidence_file,
        r.case_status::text,
        r.submitted_at,
        r.updated_at

    from public.anonymous_report_tbl r

    where r.report_id = v_report_id;

end;
$$;


ALTER FUNCTION "public"."aepm_submit_anonymous_report"("p_report_category" "text", "p_subject" "text", "p_report_description" "text", "p_evidence_file" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_track_anonymous_report"("p_reference_number" "text") RETURNS TABLE("report_id" "uuid", "report_category" "text", "subject" "text", "report_description" "text", "evidence_file" "text", "case_status" "text", "resolution" "text", "submitted_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
    v_hash text;
begin

    perform public.aepm_anonymous_require_employee();


    v_hash :=
        public.aepm_anonymous_reference_hash(
            p_reference_number
        );


    if v_hash is null then
        return;
    end if;


    return query

    select
        r.report_id,
        r.report_category::text,
        r.subject::text,
        r.report_description,
        r.evidence_file,
        r.case_status::text,

        case

            when r.case_status in (
                'Resolved',
                'Closed'
            )
            then r.resolution

            else null

        end,

        r.submitted_at,
        r.updated_at

    from public.anonymous_report_tbl r

    where r.reference_hash = v_hash

    limit 1;

end;
$$;


ALTER FUNCTION "public"."aepm_track_anonymous_report"("p_reference_number" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."aepm_update_task_assignment_progress"("p_task_id" "uuid", "p_employee_id" "uuid", "p_progress" integer) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin

    if p_progress < 0 or p_progress > 100 then
        raise exception 'Progress must be between 0 and 100';
    end if;

    update public.task_assignment_tbl
    set
        individual_progress = p_progress,

        assignment_status =
            case
                when p_progress = 100 then 'Completed'
                when p_progress > 0 then 'In Progress'
                else assignment_status
            end,

        completed_at =
            case
                when p_progress = 100
                    then coalesce(completed_at, now())
                else null
            end,

        updated_at = now()

    where task_id = p_task_id
      and employee_id = p_employee_id;

    perform public.aepm_recalculate_team_task_progress(
        p_task_id
    );

end;
$$;


ALTER FUNCTION "public"."aepm_update_task_assignment_progress"("p_task_id" "uuid", "p_employee_id" "uuid", "p_progress" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."calculate_attendance_kpi"("p_employee_id" "uuid", "p_start" "date", "p_end" "date") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_expected INTEGER;
    v_present INTEGER;
    v_late INTEGER;
    v_early INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.user_tbl
        WHERE user_id = auth.uid()
          AND role_id = 1
    ) THEN
        RAISE EXCEPTION 'Administrator access required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_employee_id IS NULL
       OR p_start IS NULL
       OR p_end IS NULL
       OR p_end < p_start THEN
        RAISE EXCEPTION 'Invalid attendance reporting period.';
    END IF;

    -- Use completed days so a current workday is not
    -- incorrectly counted as absent or incomplete.
    IF p_end >=
       (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Kuala_Lumpur')::DATE
    THEN
        RAISE EXCEPTION
            'Attendance KPI must end before today.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.user_tbl
        WHERE user_id = p_employee_id
          AND role_id = 3
    ) THEN
        RAISE EXCEPTION 'Employee not found.';
    END IF;

    SELECT COUNT(*)::INTEGER INTO v_expected
    FROM generate_series(0, p_end - p_start) AS g(n)
    WHERE EXTRACT(ISODOW FROM (p_start + g.n)) <= 6
      AND NOT EXISTS (
          SELECT 1
          FROM public.holiday_tbl h
          WHERE h.is_non_working_day = TRUE
            AND (p_start + g.n)
                BETWEEN h.start_date AND h.end_date
      );

    IF v_expected = 0 THEN
        RAISE EXCEPTION 'No scheduled workdays in this period.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.attendance_record_tbl
        WHERE employee_id = p_employee_id
          AND attendance_date BETWEEN p_start AND p_end
        GROUP BY attendance_date
        HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION
            'Duplicate attendance dates found. Review attendance first.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.attendance_record_tbl a
        WHERE a.employee_id = p_employee_id
          AND a.attendance_date BETWEEN p_start AND p_end
          AND EXTRACT(ISODOW FROM a.attendance_date) <= 6
          AND NOT EXISTS (
              SELECT 1 FROM public.holiday_tbl h
              WHERE h.is_non_working_day = TRUE
                AND a.attendance_date
                    BETWEEN h.start_date AND h.end_date
          )
    ) THEN
        RAISE EXCEPTION
            'No workday attendance data available. Review attendance first.';
    END IF;

    -- A row with no timestamps can represent an absence.
    -- One missing timestamp or inconsistent times needs review.
    IF EXISTS (
        SELECT 1
        FROM public.attendance_record_tbl a
        WHERE a.employee_id = p_employee_id
          AND a.attendance_date BETWEEN p_start AND p_end
          AND EXTRACT(ISODOW FROM a.attendance_date) <= 6
          AND NOT EXISTS (
              SELECT 1 FROM public.holiday_tbl h
              WHERE h.is_non_working_day = TRUE
                AND a.attendance_date
                    BETWEEN h.start_date AND h.end_date
          )
          AND (
              (a.check_in_time IS NULL)
                  <> (a.check_out_time IS NULL)
              OR a.check_out_time <= a.check_in_time
              OR (
                  a.check_in_time
                      AT TIME ZONE 'Asia/Kuala_Lumpur'
              )::DATE <> a.attendance_date
              OR (
                  a.check_out_time
                      AT TIME ZONE 'Asia/Kuala_Lumpur'
              )::DATE <> a.attendance_date
          )
    ) THEN
        RAISE EXCEPTION
            'Incomplete or invalid attendance records. Review attendance first.';
    END IF;

    SELECT
        COUNT(*)::INTEGER,
        (COUNT(*) FILTER (
            WHERE (
                a.check_in_time
                    AT TIME ZONE 'Asia/Kuala_Lumpur'
            )::TIME > TIME '09:00'
        ))::INTEGER,
        (COUNT(*) FILTER (
            WHERE (
                a.check_out_time
                    AT TIME ZONE 'Asia/Kuala_Lumpur'
            )::TIME <
                CASE
                    WHEN EXTRACT(ISODOW FROM a.attendance_date) = 6
                        THEN TIME '14:00'
                    ELSE TIME '18:00'
                END
        ))::INTEGER
    INTO v_present, v_late, v_early
    FROM public.attendance_record_tbl a
    WHERE a.employee_id = p_employee_id
      AND a.attendance_date BETWEEN p_start AND p_end
      AND a.check_in_time IS NOT NULL
      AND a.check_out_time IS NOT NULL
      AND EXTRACT(ISODOW FROM a.attendance_date) <= 6
      AND NOT EXISTS (
          SELECT 1 FROM public.holiday_tbl h
          WHERE h.is_non_working_day = TRUE
            AND a.attendance_date
                BETWEEN h.start_date AND h.end_date
      );

    RETURN jsonb_build_object(
        'expected_days', v_expected,
        'present_days', v_present,
        'absent_days', v_expected - v_present,
        'late_days', v_late,
        'early_leave_days', v_early,
        'attendance_rate',
            ROUND(v_present * 100.0 / v_expected, 2)
    );
END;
$$;


ALTER FUNCTION "public"."calculate_attendance_kpi"("p_employee_id" "uuid", "p_start" "date", "p_end" "date") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."can_manage_notification_settings"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT
        auth.uid() IS NOT NULL
        AND COALESCE(public.is_admin(), false)
        AND EXISTS (
            SELECT 1
            FROM public.user_tbl u
            WHERE u.user_id = auth.uid()
              AND u.role_id = 1
              AND u.account_status = 'Active'
        );
$$;


ALTER FUNCTION "public"."can_manage_notification_settings"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."can_read_system_announcement"("p_announcement_id" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT
        auth.uid() IS NOT NULL
        AND EXISTS (
            SELECT 1
            FROM public.user_tbl u
            WHERE u.user_id = auth.uid()
              AND u.account_status = 'Active'
        )
        AND EXISTS (
            SELECT 1
            FROM public.system_announcement_tbl a
            WHERE a.announcement_id = p_announcement_id
              AND (
                  a.sender_id = auth.uid()
                  OR auth.uid() = ANY(a.recipient_ids)
              )
        );
$$;


ALTER FUNCTION "public"."can_read_system_announcement"("p_announcement_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cancel_scheduled_announcement"("p_schedule_id" "uuid") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_schedule public.scheduled_announcement_tbl%ROWTYPE;
BEGIN
    IF v_user_id IS NULL
       OR NOT COALESCE(
           public.can_manage_notification_settings(), false
       ) THEN
        RAISE EXCEPTION
            'Only active administrators can cancel scheduled announcements.';
    END IF;

    SELECT *
    INTO v_schedule
    FROM public.scheduled_announcement_tbl
    WHERE schedule_id = p_schedule_id
      AND created_by = v_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Scheduled announcement not found.';
    END IF;

    -- Repeating a cancellation is safe.
    IF v_schedule.status = 'Cancelled' THEN
        RETURN jsonb_build_object(
            'schedule_id', p_schedule_id,
            'status', 'Cancelled',
            'already_cancelled', true
        );
    END IF;

    -- The sender may have completed while cancellation was waiting.
    IF v_schedule.status NOT IN ('Pending', 'Paused') THEN
        RETURN jsonb_build_object(
            'schedule_id', p_schedule_id,
            'status', v_schedule.status,
            'already_cancelled', false
        );
    END IF;

    UPDATE public.scheduled_announcement_tbl
    SET status = 'Cancelled',
        sent_at = NULL,
        last_error = NULL,
        updated_at = clock_timestamp()
    WHERE schedule_id = p_schedule_id;

    RETURN jsonb_build_object(
        'schedule_id', p_schedule_id,
        'status', 'Cancelled',
        'already_cancelled', false
    );
END;
$$;


ALTER FUNCTION "public"."cancel_scheduled_announcement"("p_schedule_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_notification_once"("p_recipient_id" "uuid", "p_title" "text", "p_message" "text", "p_type" "text", "p_task_id" "uuid", "p_escalation_id" bigint, "p_event_key" "text") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_inserted boolean := false;
    v_is_admin boolean := false;
    v_is_task_employee boolean := false;
    v_is_task_manager boolean := false;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    IF p_event_key IS NULL OR btrim(p_event_key) = '' THEN
        RAISE EXCEPTION 'Event key is required';
    END IF;

    v_is_admin := COALESCE(public.is_admin(), false);

    -- Preserve existing individual task completion notifications.
    IF p_type = 'TASK_COMPLETED' THEN
        SELECT EXISTS (
            SELECT 1
            FROM public.task_tbl t
            JOIN public.user_tbl u
                ON u.user_id = auth.uid()
            WHERE t.task_id = p_task_id
              AND t.assigned_employee_id = auth.uid()
              AND t.assigned_by = p_recipient_id
              AND t.task_status = 'Completed'
              AND u.role_id = 3
              AND p_escalation_id IS NULL
              AND p_event_key =
                  'task_completed:' || t.task_id::text
        )
        INTO v_is_task_employee;
    END IF;

    -- Manager may notify members of a task they assigned.
    IF p_type = 'TASK_ASSIGNED' THEN
        SELECT EXISTS (
            SELECT 1
            FROM public.task_tbl t
            JOIN public.user_tbl manager
                ON manager.user_id = auth.uid()
            WHERE t.task_id = p_task_id
              AND t.assigned_by = auth.uid()
              AND manager.role_id = 2
              AND p_escalation_id IS NULL
              AND (
                  -- Individual task.
                  (
                      t.assignment_type IS DISTINCT FROM 'TEAM'
                      AND t.assigned_employee_id = p_recipient_id
                      AND p_event_key =
                          'task_assigned:' || t.task_id::text
                  )

                  OR

                  -- Team task: recipient must actually be a member.
                  (
                      t.assignment_type = 'TEAM'
                      AND EXISTS (
                          SELECT 1
                          FROM public.task_assignment_tbl a
                          WHERE a.task_id = t.task_id
                            AND a.employee_id = p_recipient_id
                      )
                      AND p_event_key =
                          'team_task_assigned:'
                          || t.task_id::text
                          || ':'
                          || p_recipient_id::text
                  )
              )
        )
        INTO v_is_task_manager;
    END IF;

    IF NOT v_is_admin
       AND NOT COALESCE(v_is_task_employee, false)
       AND NOT COALESCE(v_is_task_manager, false) THEN
        RAISE EXCEPTION 'Not authorized to create this notification'
            USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.notification_tbl (
        recipient_id,
        title,
        message,
        notification_type,
        related_task_id,
        related_escalation_id,
        event_key,
        is_read
    )
    VALUES (
        p_recipient_id,
        p_title,
        p_message,
        p_type,
        p_task_id,
        p_escalation_id,
        p_event_key,
        false
    )
    ON CONFLICT (event_key) DO NOTHING
    RETURNING true INTO v_inserted;

    RETURN COALESCE(v_inserted, false);
END;
$$;


ALTER FUNCTION "public"."create_notification_once"("p_recipient_id" "uuid", "p_title" "text", "p_message" "text", "p_type" "text", "p_task_id" "uuid", "p_escalation_id" bigint, "p_event_key" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_announcement_recipients"() RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
BEGIN
    IF auth.uid() IS NULL
       OR NOT COALESCE(public.is_admin(), false)
       OR NOT EXISTS (
           SELECT 1
           FROM public.user_tbl
           WHERE user_id = auth.uid()
             AND role_id = 1
             AND account_status = 'Active'
       ) THEN
        RAISE EXCEPTION 'Administrator access required'
            USING ERRCODE = '42501';
    END IF;

    RETURN (
        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'user_id', u.user_id,
                    'full_name', u.full_name,
                    'employee_id', u.employee_id,
                    'role_id', u.role_id,
                    'department', u.department
                )
                ORDER BY u.full_name, u.user_id
            ),
            '[]'::jsonb
        )
        FROM public.user_tbl u
        WHERE u.account_status = 'Active'
          AND u.role_id IN (2, 3)
    );
END;
$$;


ALTER FUNCTION "public"."get_announcement_recipients"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_manager_performance_reports"("p_employee_id" "uuid" DEFAULT NULL::"uuid", "p_department" "text" DEFAULT NULL::"text", "p_period_start" "date" DEFAULT NULL::"date", "p_period_end" "date" DEFAULT NULL::"date", "p_limit" integer DEFAULT 100, "p_offset" integer DEFAULT 0) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_manager_id uuid := auth.uid();
    v_department text := NULLIF(btrim(p_department), '');
    v_result jsonb;
BEGIN
    IF v_manager_id IS NULL OR NOT EXISTS (
        SELECT 1
        FROM public.user_tbl AS u
        WHERE u.user_id = v_manager_id
          AND u.role_id = 2
          AND u.account_status = 'Active'
    ) THEN
        RAISE EXCEPTION
            'Only active managers can access performance reports.';
    END IF;

    IF p_limit IS NULL
       OR p_limit NOT BETWEEN 1 AND 500
       OR p_offset IS NULL
       OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid report pagination.';
    END IF;

    -- A period filter must contain both dates.
    IF (p_period_start IS NULL) <> (p_period_end IS NULL) THEN
        RAISE EXCEPTION
            'Select both the evaluation start date and end date.';
    END IF;

    IF p_period_start IS NOT NULL
       AND p_period_end < p_period_start THEN
        RAISE EXCEPTION 'Invalid evaluation period.';
    END IF;

    IF p_employee_id IS NOT NULL AND NOT EXISTS (
        SELECT 1
        FROM public.user_tbl AS u
        WHERE u.user_id = p_employee_id
          AND u.manager_id = v_manager_id
          AND u.role_id = 3
    ) THEN
        RAISE EXCEPTION
            'The selected employee is not in your team.';
    END IF;

    WITH latest_results AS (
        SELECT DISTINCT ON (
            k.employee_id,
            k.evaluation_start_date,
            k.evaluation_end_date
        )
            k.result_id,
            k.employee_id,
            u.employee_id AS employee_number,
            u.full_name,
            u.department,
            u.account_status,
            k.config_id,
            k.evaluation_start_date,
            k.evaluation_end_date,
            k.productivity_score,
            k.timeliness_score,
            k.completion_rate,
            k.attendance_score,
            k.overall_kpi_score,
            k.performance_status,
            k.calculated_at
        FROM public.kpi_result_tbl AS k
        JOIN public.user_tbl AS u
          ON u.user_id = k.employee_id
        WHERE u.manager_id = v_manager_id
          AND u.role_id = 3
          AND (
              p_employee_id IS NULL
              OR k.employee_id = p_employee_id
          )
          AND (
              v_department IS NULL
              OR btrim(u.department) = v_department
          )
          AND (
              p_period_start IS NULL
              OR (
                  k.evaluation_start_date = p_period_start
                  AND k.evaluation_end_date = p_period_end
              )
          )
        ORDER BY
            k.employee_id,
            k.evaluation_start_date,
            k.evaluation_end_date,
            k.calculated_at DESC,
            k.result_id DESC
    ),
    report_rows AS (
        SELECT
            r.*,
            c.config_name
        FROM latest_results AS r
        LEFT JOIN public.kpi_config_tbl AS c
          ON c.config_id = r.config_id
    ),
    page_rows AS (
        SELECT *
        FROM report_rows
        ORDER BY
            evaluation_end_date DESC,
            evaluation_start_date DESC,
            full_name,
            employee_id,
            result_id DESC
        LIMIT p_limit
        OFFSET p_offset
    )
    SELECT jsonb_build_object(
        'total_count',
        (SELECT count(*) FROM report_rows),

        'limit',
        p_limit,

        'offset',
        p_offset,

        'rows',
        COALESCE(
            (
                SELECT jsonb_agg(
                    to_jsonb(p)
                    ORDER BY
                        p.evaluation_end_date DESC,
                        p.evaluation_start_date DESC,
                        p.full_name,
                        p.employee_id,
                        p.result_id DESC
                )
                FROM page_rows AS p
            ),
            '[]'::jsonb
        )
    )
    INTO v_result;

    RETURN v_result;
END;
$$;


ALTER FUNCTION "public"."get_manager_performance_reports"("p_employee_id" "uuid", "p_department" "text", "p_period_start" "date", "p_period_end" "date", "p_limit" integer, "p_offset" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_manager_report_options"() RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_manager_id uuid := auth.uid();
    v_employees jsonb;
    v_departments jsonb;
    v_periods jsonb;
BEGIN
    IF v_manager_id IS NULL OR NOT EXISTS (
        SELECT 1
        FROM public.user_tbl AS u
        WHERE u.user_id = v_manager_id
          AND u.role_id = 2
          AND u.account_status = 'Active'
    ) THEN
        RAISE EXCEPTION
            'Only active managers can access report options.';
    END IF;

    -- Include current direct reports even if they have no KPI results.
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'user_id', u.user_id,
                'employee_number', u.employee_id,
                'full_name', u.full_name,
                'department', btrim(u.department),
                'account_status', u.account_status
            )
            ORDER BY u.full_name, u.user_id
        ),
        '[]'::jsonb
    )
    INTO v_employees
    FROM public.user_tbl AS u
    WHERE u.manager_id = v_manager_id
      AND u.role_id = 3;

    SELECT COALESCE(
        jsonb_agg(d.department ORDER BY d.department),
        '[]'::jsonb
    )
    INTO v_departments
    FROM (
        SELECT DISTINCT btrim(u.department) AS department
        FROM public.user_tbl AS u
        WHERE u.manager_id = v_manager_id
          AND u.role_id = 3
          AND NULLIF(btrim(u.department), '') IS NOT NULL
    ) AS d;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'start_date', p.evaluation_start_date,
                'end_date', p.evaluation_end_date
            )
            ORDER BY
                p.evaluation_end_date DESC,
                p.evaluation_start_date DESC
        ),
        '[]'::jsonb
    )
    INTO v_periods
    FROM (
        SELECT DISTINCT
            k.evaluation_start_date,
            k.evaluation_end_date
        FROM public.kpi_result_tbl AS k
        JOIN public.user_tbl AS u
          ON u.user_id = k.employee_id
        WHERE u.manager_id = v_manager_id
          AND u.role_id = 3
    ) AS p;

    RETURN jsonb_build_object(
        'employees', v_employees,
        'departments', v_departments,
        'periods', v_periods
    );
END;
$$;


ALTER FUNCTION "public"."get_manager_report_options"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_scheduled_announcement_detail"("p_schedule_id" "uuid") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_schedule public.scheduled_announcement_tbl%ROWTYPE;
    v_selected_recipients jsonb;
BEGIN
    IF v_user_id IS NULL
       OR NOT COALESCE(
           public.can_manage_notification_settings(), false
       ) THEN
        RAISE EXCEPTION
            'Only active administrators can view scheduled announcements.';
    END IF;

    SELECT *
    INTO v_schedule
    FROM public.scheduled_announcement_tbl
    WHERE schedule_id = p_schedule_id
      AND created_by = v_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Scheduled announcement not found.';
    END IF;

    -- Preserve selected IDs even if a user is no longer available.
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'user_id', r.user_id,
                'full_name', COALESCE(u.full_name, 'Unavailable user'),
                'employee_id', u.employee_id,
                'account_status', u.account_status
            )
            ORDER BY u.full_name NULLS LAST, r.user_id
        ),
        '[]'::jsonb
    )
    INTO v_selected_recipients
    FROM unnest(v_schedule.requested_recipient_ids) AS r(user_id)
    LEFT JOIN public.user_tbl AS u
        ON u.user_id = r.user_id;

    RETURN jsonb_build_object(
        'schedule_id', v_schedule.schedule_id,
        'subject', v_schedule.subject,
        'message', v_schedule.message,
        'audience', v_schedule.audience,
        'selected_recipients', v_selected_recipients,
        'scheduled_at', v_schedule.scheduled_at,
        'status', v_schedule.status,
        'sent_at', v_schedule.sent_at,
        'last_error', v_schedule.last_error,
        'created_at', v_schedule.created_at,
        'attachments', v_schedule.attachments,
        'links', v_schedule.links
    );
END;
$$;


ALTER FUNCTION "public"."get_scheduled_announcement_detail"("p_schedule_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_system_announcement_detail"("p_announcement_id" "uuid" DEFAULT NULL::"uuid", "p_notification_id" "uuid" DEFAULT NULL::"uuid") RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_id uuid;
    v_result jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    IF (p_announcement_id IS NULL)
       = (p_notification_id IS NULL) THEN
        RAISE EXCEPTION
            'Provide either an announcement ID or a notification ID';
    END IF;

    IF p_notification_id IS NOT NULL THEN
        SELECT a.announcement_id
        INTO v_id
        FROM public.notification_tbl n
        JOIN public.system_announcement_tbl a
          ON n.event_key =
             'system_announcement:' || a.announcement_id::text
             || ':' || auth.uid()::text
        WHERE n.notification_id = p_notification_id
          AND n.recipient_id = auth.uid()
          AND n.notification_type = 'SYSTEM_ANNOUNCEMENT';
    ELSE
        v_id := p_announcement_id;
    END IF;

    IF v_id IS NULL
       OR NOT public.can_read_system_announcement(v_id) THEN
        RAISE EXCEPTION 'Announcement unavailable or access denied'
            USING ERRCODE = '42501';
    END IF;

    SELECT jsonb_build_object(
        'announcement_id', a.announcement_id,
        'subject', a.subject,
        'message', a.message,
        'sent_at', a.sent_at,
        'attachments', COALESCE(
            (
                SELECT jsonb_agg(
                    jsonb_build_object(
                        'file_name', f.file_name,
                        'storage_path', f.storage_path,
                        'file_size', f.file_size,
                        'mime_type', f.mime_type
                    )
                    ORDER BY f.display_order
                )
                FROM public.announcement_attachment_tbl f
                WHERE f.announcement_id = a.announcement_id
            ),
            '[]'::jsonb
        ),
        'links', COALESCE(
            (
                SELECT jsonb_agg(
                    jsonb_build_object(
                        'label', l.label,
                        'url', l.url
                    )
                    ORDER BY l.display_order
                )
                FROM public.announcement_link_tbl l
                WHERE l.announcement_id = a.announcement_id
            ),
            '[]'::jsonb
        )
    )
    INTO v_result
    FROM public.system_announcement_tbl a
    WHERE a.announcement_id = v_id;

    RETURN v_result;
END;
$$;


ALTER FUNCTION "public"."get_system_announcement_detail"("p_announcement_id" "uuid", "p_notification_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."handle_completed_prerequisite_task"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    dependency_record record;
BEGIN

    -- Only care when task_status actually changes
    IF OLD.task_status IS DISTINCT FROM NEW.task_status THEN

        FOR dependency_record IN

            SELECT DISTINCT next_task_id
            FROM public.task_dependency_tbl
            WHERE prerequisite_task_id = NEW.task_id
              AND rule_status = 'Active'

        LOOP

            PERFORM public.refresh_task_dependency_status(
                dependency_record.next_task_id
            );

        END LOOP;

    END IF;


    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."handle_completed_prerequisite_task"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."handle_dependency_rule_change"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_next_task_id uuid;
BEGIN

    -- INSERT / UPDATE
    IF TG_OP = 'INSERT' OR TG_OP = 'UPDATE' THEN

        v_next_task_id := NEW.next_task_id;

        PERFORM public.refresh_task_dependency_status(
            v_next_task_id
        );


        -- If UPDATE changed next_task_id,
        -- refresh old task too
        IF TG_OP = 'UPDATE'
           AND OLD.next_task_id IS DISTINCT FROM NEW.next_task_id THEN

            PERFORM public.refresh_task_dependency_status(
                OLD.next_task_id
            );

        END IF;


        RETURN NEW;
    END IF;


    -- DELETE
    IF TG_OP = 'DELETE' THEN

        PERFORM public.refresh_task_dependency_status(
            OLD.next_task_id
        );

        RETURN OLD;
    END IF;


    RETURN NULL;
END;
$$;


ALTER FUNCTION "public"."handle_dependency_rule_change"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."is_admin"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.user_tbl
        WHERE user_id = auth.uid()
          AND role_id = 1
          AND account_status = 'Active'
    );
$$;


ALTER FUNCTION "public"."is_admin"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."is_manager"() RETURNS boolean
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.user_tbl
        WHERE user_id = auth.uid()
          AND role_id = 2
          AND account_status = 'Active'
    );
$$;


ALTER FUNCTION "public"."is_manager"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."list_announcement_recipients"() RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
BEGIN
    IF auth.uid() IS NULL
       OR NOT COALESCE(public.is_admin(), false)
       OR NOT EXISTS (
           SELECT 1
           FROM public.user_tbl
           WHERE user_id = auth.uid()
             AND role_id = 1
             AND account_status = 'Active'
       ) THEN
        RAISE EXCEPTION 'Only an active administrator can list recipients'
            USING ERRCODE = '42501';
    END IF;

    RETURN (
        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'user_id', u.user_id,
                    'full_name', u.full_name,
                    'employee_id', u.employee_id,
                    'role_id', u.role_id,
                    'department', u.department
                )
                ORDER BY u.full_name, u.user_id
            ),
            '[]'::jsonb
        )
        FROM public.user_tbl u
        WHERE u.account_status = 'Active'
          AND u.role_id IN (2, 3)
    );
END;
$$;


ALTER FUNCTION "public"."list_announcement_recipients"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."manager_handle_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text" DEFAULT NULL::"text") RETURNS TABLE("action_taken" "text", "task_id" "uuid", "resulting_deadline" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_manager uuid := auth.uid();
    v_action text := lower(btrim(coalesce(p_action, '')));
    v_note text := nullif(btrim(coalesce(p_note, '')), '');
    v_e record;
    v_task record;
    v_assignment record;
    v_rule record;
    v_new_due timestamptz;
BEGIN
    IF v_manager IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF v_action NOT IN ('approve', 'reject', 'acknowledge', 'note') THEN
        RAISE EXCEPTION 'Invalid action';
    END IF;
    IF length(coalesce(v_note, '')) > 2000 THEN
        RAISE EXCEPTION 'Follow-up note must be 2000 characters or fewer';
    END IF;
    IF v_action = 'note' AND v_note IS NULL THEN
        RAISE EXCEPTION 'Follow-up note cannot be empty';
    END IF;
    -- Lock task first, then escalation, matching the scheduler's task-first order.
    SELECT t.task_id, t.due_date, t.assigned_employee_id,
           t.task_status, t.completion_date, t.assignment_type
      INTO v_task
      FROM public.task_tbl t
      JOIN public.task_escalation_tbl e ON e.task_id = t.task_id
      WHERE e.escalation_id = p_escalation_id
      FOR UPDATE OF t;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Escalation not found';
    END IF;
    SELECT e.* INTO v_e
      FROM public.task_escalation_tbl e
      WHERE e.escalation_id = p_escalation_id
      FOR UPDATE;

    -- Resolve the selected case to its own member assignment.
    -- Keep the shared task's cancellation state authoritative.
    IF v_task.assignment_type = 'TEAM' THEN
        SELECT a.* INTO v_assignment
        FROM public.task_assignment_tbl a
        WHERE a.task_id = v_task.task_id
          AND a.employee_id = v_e.employee_id
        FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Employee is no longer assigned to this team task';
        END IF;
        v_task.assigned_employee_id := v_assignment.employee_id;
        v_task.due_date := v_assignment.due_date;
        v_task.completion_date := v_assignment.completed_at;
        IF lower(v_task.task_status) <> 'cancelled' THEN
            v_task.task_status := v_assignment.assignment_status;
        END IF;
    END IF;
    -- Authenticated caller must be role 2 AND the employee's current manager.
    IF NOT EXISTS (
        SELECT 1 FROM public.user_tbl m
        JOIN public.user_tbl u ON u.manager_id = m.user_id
        WHERE m.user_id = v_manager AND m.role_id = 2
          AND u.user_id = v_e.employee_id
          AND u.user_id = v_task.assigned_employee_id
    ) THEN
        RAISE EXCEPTION 'Not authorized for this employee';
    END IF;
    IF v_action IN ('approve', 'reject') THEN
        IF v_e.current_level <> 1 OR v_e.rule_id IS NULL THEN
            RAISE EXCEPTION 'Only Level 1 supports deadline extension decisions';
        END IF;
        IF v_e.manager_decision IS NOT NULL THEN
            RAISE EXCEPTION 'Escalation already has a manager decision';
        END IF;
        IF lower(v_e.status) <> 'active' THEN
            RAISE EXCEPTION 'Escalation is not active';
        END IF;
        IF v_task.completion_date IS NOT NULL OR
           lower(v_task.task_status) IN ('completed','cancelled','rejected') THEN
            RAISE EXCEPTION 'Task is already closed';
        END IF;
        IF v_task.due_date IS DISTINCT FROM v_e.previous_deadline THEN
            RAISE EXCEPTION 'Task deadline has changed since this escalation';
        END IF;
        SELECT r.* INTO v_rule FROM public.escalation_rule_tbl r
         WHERE r.rule_id = v_e.rule_id
           AND r.escalation_level = 1
           AND r.action_type = 'Deadline Extension'
           AND lower(r.status) = 'active';
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Active Level 1 deadline extension rule not found';
        END IF;
        IF v_action = 'approve' THEN
            IF v_rule.extension_days IS NULL OR v_rule.extension_days < 1
               OR v_rule.extension_days > 365 THEN
                RAISE EXCEPTION 'Invalid configured extension days';
            END IF;
            -- Extension is counted from the later of the old deadline or approval time.
            v_new_due := greatest(v_task.due_date, now())
                         + make_interval(days => v_rule.extension_days);
            IF v_task.assignment_type = 'TEAM' THEN
                UPDATE public.task_assignment_tbl a
                   SET due_date = v_new_due, updated_at = now()
                 WHERE a.assignment_id = v_assignment.assignment_id;
            ELSE
                UPDATE public.task_tbl t
                   SET due_date = v_new_due, updated_at = now()
                 WHERE t.task_id = v_task.task_id;
            END IF;
            UPDATE public.task_escalation_tbl e
               SET manager_decision = 'Approved', decided_by = v_manager,
                   decided_at = now(), new_deadline = v_new_due,
                   follow_up_note = coalesce(v_note, e.follow_up_note),
                   note_updated_at = CASE WHEN v_note IS NOT NULL THEN now()
                                          ELSE e.note_updated_at END,
                   status = 'Resolved', resolved_at = now()
             WHERE e.escalation_id = p_escalation_id;
            IF v_task.assignment_type IS DISTINCT FROM 'TEAM' THEN
            -- The new deadline becomes the next possible missed-deadline event.
            UPDATE public.aepm_deadline_state_tbl s
               SET tracked_deadline = v_new_due, processed = false,
                   updated_at = now()
             WHERE s.task_id = v_task.task_id;
IF NOT FOUND THEN
    -- AEPM_REPAIR_MISSING_DEADLINE_STATE_V1
    -- Authorization and the task row lock are already established.
    INSERT INTO public.aepm_deadline_state_tbl (
        task_id,
        tracked_deadline,
        missed_count,
        processed,
        updated_at
    )
    SELECT
        v_task.task_id,
        v_new_due,
        greatest(
            1,
            coalesce(max(h.missed_deadline_count), 1)
        ),
        false,
        now()
    FROM public.task_escalation_tbl h
    WHERE h.task_id = v_task.task_id
    ON CONFLICT DO NOTHING;
    UPDATE public.aepm_deadline_state_tbl s
    SET
        tracked_deadline = v_new_due,
        processed = false,
        updated_at = now()
    WHERE s.task_id = v_task.task_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Unable to initialize deadline tracking state';
    END IF;
END IF;
            END IF;
            INSERT INTO public.notification_tbl
              (recipient_id,title,message,notification_type,related_task_id,
               related_escalation_id,event_key,is_read)
            VALUES
              (v_task.assigned_employee_id,'Deadline Extension Approved',
               'Your manager approved a deadline extension for your task.',
               'Deadline Escalation',v_task.task_id,p_escalation_id,
               'escalation:decision:approved:' || p_escalation_id::text,false)
            ON CONFLICT (event_key) DO NOTHING;
        ELSE
            v_new_due := v_task.due_date;
            UPDATE public.task_escalation_tbl e
               SET manager_decision = 'Rejected', decided_by = v_manager,
                   decided_at = now(),
                   follow_up_note = coalesce(v_note, e.follow_up_note),
                   note_updated_at = CASE WHEN v_note IS NOT NULL THEN now()
                                          ELSE e.note_updated_at END,
                   status = 'Resolved', resolved_at = now()
             WHERE e.escalation_id = p_escalation_id;
            -- No new deadline: do not increase missed_count.
            INSERT INTO public.notification_tbl
              (recipient_id,title,message,notification_type,related_task_id,
               related_escalation_id,event_key,is_read)
            VALUES
              (v_task.assigned_employee_id,'Deadline Extension Rejected',
               'Your manager did not approve a deadline extension. Please follow up with your manager.',
               'Deadline Escalation',v_task.task_id,p_escalation_id,
               'escalation:decision:rejected:' || p_escalation_id::text,false)
            ON CONFLICT (event_key) DO NOTHING;
        END IF;
    ELSIF v_action = 'acknowledge' THEN
        UPDATE public.task_escalation_tbl e
           SET acknowledged_by = coalesce(e.acknowledged_by, v_manager),
               acknowledged_at = coalesce(e.acknowledged_at, now()),
               follow_up_note = coalesce(v_note, e.follow_up_note),
               note_updated_at = CASE WHEN v_note IS NOT NULL THEN now()
                                      ELSE e.note_updated_at END
         WHERE e.escalation_id = p_escalation_id;
        v_new_due := v_task.due_date;
    ELSE
        UPDATE public.task_escalation_tbl e
           SET follow_up_note = v_note, note_updated_at = now()
         WHERE e.escalation_id = p_escalation_id;
        v_new_due := v_task.due_date;
    END IF;
    RETURN QUERY SELECT v_action, v_task.task_id, v_new_due;
END;
$$;


ALTER FUNCTION "public"."manager_handle_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."manager_handle_level2_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") RETURNS TABLE("action_taken" "text", "task_id" "uuid", "decision" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_manager uuid := auth.uid();
    v_action text := lower(btrim(coalesce(p_action, '')));
    v_note text := nullif(btrim(coalesce(p_note, '')), '');
    v_e record;
    v_task record;
    v_assignment record;
    v_decision text;
BEGIN
    -- 1. Authentication
    IF v_manager IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;
    -- 2. Allowed Level 2 actions
    IF v_action NOT IN ('adjust', 'keep') THEN
        RAISE EXCEPTION 'Invalid Level 2 action';
    END IF;
    -- 3. Follow-up note is required
    IF v_note IS NULL THEN
        RAISE EXCEPTION 'Please provide a follow-up note';
    END IF;
    IF length(v_note) > 2000 THEN
        RAISE EXCEPTION
            'Follow-up note must be 2000 characters or fewer';
    END IF;
    -- 4. Lock task first
    SELECT
        t.task_id,
        t.assigned_employee_id,
        t.task_status,
        t.completion_date,
        t.due_date,
        t.assignment_type
    INTO v_task
    FROM public.task_tbl t
    JOIN public.task_escalation_tbl e
        ON e.task_id = t.task_id
    WHERE e.escalation_id = p_escalation_id
    FOR UPDATE OF t;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Escalation not found';
    END IF;
    -- 5. Lock escalation
    SELECT e.*
    INTO v_e
    FROM public.task_escalation_tbl e
    WHERE e.escalation_id = p_escalation_id
    FOR UPDATE;

    -- Resolve the selected case to its own member assignment.
    -- Keep the shared task's cancellation state authoritative.
    IF v_task.assignment_type = 'TEAM' THEN
        SELECT a.* INTO v_assignment
        FROM public.task_assignment_tbl a
        WHERE a.task_id = v_task.task_id
          AND a.employee_id = v_e.employee_id
        FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Employee is no longer assigned to this team task';
        END IF;
        v_task.assigned_employee_id := v_assignment.employee_id;
        v_task.due_date := v_assignment.due_date;
        v_task.completion_date := v_assignment.completed_at;
        IF lower(v_task.task_status) <> 'cancelled' THEN
            v_task.task_status := v_assignment.assignment_status;
        END IF;
    END IF;
    -- 6. Verify manager authorization
    IF NOT EXISTS (
        SELECT 1
        FROM public.user_tbl m
        JOIN public.user_tbl u
            ON u.manager_id = m.user_id
        WHERE m.user_id = v_manager
          AND m.role_id = 2
          AND u.user_id = v_e.employee_id
          AND u.user_id = v_task.assigned_employee_id
    ) THEN
        RAISE EXCEPTION
            'Not authorized for this employee';
    END IF;
    -- 7. Only Level 2
    IF v_e.current_level <> 2 THEN
        RAISE EXCEPTION
            'This function only supports Level 2';
    END IF;
    -- 8. Validate active Reduce Complexity rule
    IF NOT EXISTS (
        SELECT 1
        FROM public.escalation_rule_tbl r
        WHERE r.rule_id = v_e.rule_id
          AND r.escalation_level = 2
          AND r.action_type = 'Reduce Complexity'
          AND lower(r.status) = 'active'
    ) THEN
        RAISE EXCEPTION
            'Active Level 2 Reduce Complexity rule not found';
    END IF;
    -- 9. Prevent repeated decisions
    IF lower(v_e.status) <> 'active' THEN
        RAISE EXCEPTION
            'Escalation is already resolved';
    END IF;
    IF v_e.manager_decision IS NOT NULL THEN
        RAISE EXCEPTION
            'Manager decision already recorded';
    END IF;
    IF v_task.completion_date IS NOT NULL
       OR lower(v_task.task_status)
          IN ('completed', 'cancelled', 'rejected') THEN
        RAISE EXCEPTION 'Task is already closed';
    END IF;
    -- 10. Determine decision
    IF v_action = 'adjust' THEN
        v_decision := 'Adjustment Planned';
    ELSE
        v_decision := 'No Adjustment';
    END IF;
    -- 11. Save manager decision
    UPDATE public.task_escalation_tbl e
    SET
        manager_decision = v_decision,
        decided_by = v_manager,
        decided_at = now(),
        follow_up_note = v_note,
        note_updated_at = now(),
        acknowledged_by =
            coalesce(e.acknowledged_by, v_manager),
        acknowledged_at =
            coalesce(e.acknowledged_at, now()),
        status = 'Resolved',
        resolved_at = now()
    WHERE e.escalation_id = p_escalation_id;
    -- 12. Notify employee exactly once
    INSERT INTO public.notification_tbl (
        recipient_id,
        title,
        message,
        notification_type,
        related_task_id,
        related_escalation_id,
        event_key,
        is_read
    )
    VALUES (
        v_task.assigned_employee_id,
        'Level 2 Escalation Reviewed',
        CASE
            WHEN v_action = 'adjust' THEN
                'Your manager has proposed a task complexity adjustment. '
                || 'Please review the follow-up note.'
            ELSE
                'Your manager has decided to keep the current task. '
                || 'Please review the follow-up note.'
        END,
        'Deadline Escalation',
        v_task.task_id,
        p_escalation_id,
        'escalation:level2:decision:'
            || p_escalation_id::text,
        false
    )
    ON CONFLICT (event_key) DO NOTHING;
    -- 13. Return result
    RETURN QUERY
    SELECT
        v_action,
        v_task.task_id,
        v_decision;
END;
$$;


ALTER FUNCTION "public"."manager_handle_level2_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."manager_handle_level3_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") RETURNS TABLE("escalation_id" bigint, "resulting_deadline" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_manager_id uuid;
    v_escalation public.task_escalation_tbl%ROWTYPE;
    v_deadline timestamptz;
BEGIN
    v_manager_id := auth.uid();
    IF v_manager_id IS NULL THEN
        RAISE EXCEPTION 'Please log in again.';
    END IF;
    -- Only Manager accounts can resolve a risk alert.
    IF NOT EXISTS (
        SELECT 1
        FROM public.user_tbl u
        WHERE u.user_id = v_manager_id
          AND u.role_id = 2
          AND u.account_status = 'Active'
    ) THEN
        RAISE EXCEPTION 'Only active managers can perform this action.';
    END IF;
    PERFORM t.task_id
    FROM public.task_tbl t
    JOIN public.task_escalation_tbl e ON e.task_id = t.task_id
    WHERE e.escalation_id = p_escalation_id
    FOR UPDATE OF t;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Escalation record not found.';
    END IF;
    -- Lock the escalation to prevent concurrent decisions.
    SELECT *
    INTO v_escalation
    FROM public.task_escalation_tbl e
    WHERE e.escalation_id = p_escalation_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Escalation record not found.';
    END IF;
    IF v_escalation.current_level <> 3 THEN
        RAISE EXCEPTION 'This action is only available for Level 3.';
    END IF;
    IF v_escalation.status <> 'Active' THEN
        RAISE EXCEPTION 'This risk alert has already been resolved.';
    END IF;
    -- Manager must manage the employee assigned to this task.
    SELECT CASE WHEN t.assignment_type = 'TEAM'
                THEN a.due_date ELSE t.due_date END
    INTO v_deadline
    FROM public.task_tbl t
    JOIN public.user_tbl u ON u.user_id = v_escalation.employee_id
    LEFT JOIN public.task_assignment_tbl a
      ON a.task_id = t.task_id AND a.employee_id = v_escalation.employee_id
    WHERE t.task_id = v_escalation.task_id
      AND u.manager_id = v_manager_id
      AND (
          (t.assignment_type = 'TEAM' AND a.assignment_id IS NOT NULL)
          OR (t.assignment_type IS DISTINCT FROM 'TEAM'
              AND t.assigned_employee_id = v_escalation.employee_id)
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not authorized to manage this escalation.';
    END IF;
    IF lower(trim(coalesce(p_action, ''))) <> 'resolve' THEN
        RAISE EXCEPTION 'Unsupported Level 3 action.';
    END IF;
    IF length(trim(coalesce(p_note, ''))) = 0 THEN
        RAISE EXCEPTION 'Please enter a performance risk follow-up note.';
    END IF;
    IF length(p_note) > 2000 THEN
        RAISE EXCEPTION 'Note must be 2000 characters or fewer.';
    END IF;
    UPDATE public.task_escalation_tbl e
    SET
        status = 'Resolved',
        manager_decision = 'Risk Reviewed',
        decided_by = v_manager_id,
        decided_at = now(),
        resolved_at = now(),
        acknowledged_by = COALESCE(
            e.acknowledged_by, v_manager_id
        ),
        acknowledged_at = COALESCE(
            e.acknowledged_at, now()
        ),
        follow_up_note = trim(p_note),
        note_updated_at = now()
    WHERE e.escalation_id = p_escalation_id;
    RETURN QUERY
    SELECT p_escalation_id, v_deadline;
END;
$$;


ALTER FUNCTION "public"."manager_handle_level3_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."notify_holiday_changes"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_title text;
    v_message text;
    v_type text;
    v_start date;
    v_end date;
    v_event_id text := pg_catalog.gen_random_uuid()::text;
BEGIN

    -- Do not notify when nothing meaningful changed.
    IF TG_OP = 'UPDATE' THEN
        IF ROW(
            NEW.holiday_name,
            NEW.holiday_date,
            NEW.start_date,
            NEW.end_date,
            NEW.description,
            NEW.is_non_working_day
        ) IS NOT DISTINCT FROM ROW(
            OLD.holiday_name,
            OLD.holiday_date,
            OLD.start_date,
            OLD.end_date,
            OLD.description,
            OLD.is_non_working_day
        ) THEN
            RETURN NEW;
        END IF;
    END IF;

    IF TG_OP = 'DELETE' THEN

        v_title := 'Holiday Cancelled';
        v_type := 'HOLIDAY_DELETED';

        v_start := COALESCE(
            OLD.start_date,
            OLD.holiday_date
        );

        v_end := COALESCE(
            OLD.end_date,
            OLD.holiday_date,
            v_start
        );

        v_message := pg_catalog.format(
            'The holiday "%s" (%s to %s) has been cancelled.',
            OLD.holiday_name,
            v_start,
            v_end
        );

    ELSIF TG_OP = 'INSERT' THEN

        v_title := 'New Holiday Announced';
        v_type := 'HOLIDAY_ADDED';

        v_start := COALESCE(
            NEW.start_date,
            NEW.holiday_date
        );

        v_end := COALESCE(
            NEW.end_date,
            NEW.holiday_date,
            v_start
        );

        v_message := pg_catalog.format(
            'A new holiday "%s" has been announced from %s to %s. Please review your work schedule.',
            NEW.holiday_name,
            v_start,
            v_end
        );

    ELSE

        v_title := 'Holiday Updated';
        v_type := 'HOLIDAY_UPDATED';

        v_start := COALESCE(
            NEW.start_date,
            NEW.holiday_date
        );

        v_end := COALESCE(
            NEW.end_date,
            NEW.holiday_date,
            v_start
        );

        v_message := pg_catalog.format(
            'Holiday "%s" has been updated. Date: %s to %s. Please review your work schedule.',
            NEW.holiday_name,
            v_start,
            v_end
        );

    END IF;

    INSERT INTO public.notification_tbl (
        recipient_id,
        title,
        message,
        notification_type,
        event_key,
        is_read
    )
    SELECT
        u.user_id,
        v_title,
        v_message,
        v_type,
        'holiday:' || v_event_id || ':' || u.user_id,
        false
    FROM public.user_tbl u
    WHERE u.role_id IN (2, 3)
      AND LOWER(u.account_status) = 'active';

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."notify_holiday_changes"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."notify_task_cancelled"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN

    -- Only run when status actually changes TO Cancelled
    IF lower(coalesce(NEW.task_status, ''))
           <> 'cancelled'
       OR lower(coalesce(OLD.task_status, ''))
           = 'cancelled'
    THEN
        RETURN NEW;
    END IF;


    -- =====================================================
    -- INDIVIDUAL TASK
    -- =====================================================

    IF NEW.assigned_employee_id IS NOT NULL THEN

        INSERT INTO public.notification_tbl (
            recipient_id,
            title,
            message,
            notification_type,
            related_task_id,
            event_key,
            is_read
        )
        VALUES (
            NEW.assigned_employee_id,

            'Task Cancelled',

            'The task "'
                || COALESCE(NEW.task_title, 'Task')
                || '" has been cancelled. No further work is required.',

            'TASK_CANCELLED',

            NEW.task_id,

            'task_cancelled:'
                || NEW.task_id::text
                || ':'
                || NEW.assigned_employee_id::text,

            false
        )
        ON CONFLICT (event_key)
        DO NOTHING;


    -- =====================================================
    -- TEAM TASK
    -- =====================================================

    ELSE

        INSERT INTO public.notification_tbl (
            recipient_id,
            title,
            message,
            notification_type,
            related_task_id,
            event_key,
            is_read
        )
        SELECT
            ta.employee_id,

            'Team Task Cancelled',

            'The team task "'
                || COALESCE(NEW.task_title, 'Task')
                || '" has been cancelled. No further work is required.',

            'TASK_CANCELLED',

            NEW.task_id,

            'task_cancelled:'
                || NEW.task_id::text
                || ':'
                || ta.employee_id::text,

            false

        FROM public.task_assignment_tbl ta

        WHERE ta.task_id = NEW.task_id

        ON CONFLICT (event_key)
        DO NOTHING;

    END IF;


    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."notify_task_cancelled"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."notify_working_hours_changes"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_event_id text :=
        pg_catalog.gen_random_uuid()::text;

    v_message text;
BEGIN

    -- Ignore updates that do not change settings.
    IF ROW(
        NEW.is_working_day,
        NEW.start_time,
        NEW.end_time,
        NEW.break_start_time,
        NEW.break_end_time,
        NEW.grace_period_minutes
    ) IS NOT DISTINCT FROM ROW(
        OLD.is_working_day,
        OLD.start_time,
        OLD.end_time,
        OLD.break_start_time,
        OLD.break_end_time,
        OLD.grace_period_minutes
    ) THEN
        RETURN NEW;
    END IF;

    v_message := pg_catalog.format(
        'Working hours for %s have been updated. Working day: %s. Time: %s to %s. Break: %s to %s. Grace period: %s minutes.',
        NEW.day_of_week,
        CASE
            WHEN NEW.is_working_day THEN 'Yes'
            ELSE 'No'
        END,
        COALESCE(NEW.start_time::text, '-'),
        COALESCE(NEW.end_time::text, '-'),
        COALESCE(NEW.break_start_time::text, '-'),
        COALESCE(NEW.break_end_time::text, '-'),
        NEW.grace_period_minutes
    );

    INSERT INTO public.notification_tbl (
        recipient_id,
        title,
        message,
        notification_type,
        event_key,
        is_read
    )
    SELECT
        u.user_id,
        'Working Hours Updated',
        v_message,
        'WORKING_HOURS_UPDATED',
        'working-hours:' || v_event_id || ':' || u.user_id,
        false
    FROM public.user_tbl u
    WHERE u.role_id IN (2, 3)
      AND LOWER(u.account_status) = 'active';

    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."notify_working_hours_changes"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."process_aepm_deadlines"() RETURNS TABLE("reminders_created" integer, "escalations_created" integer, "escalation_notifications_created" integer)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    t record;
    h record;
    r record;
    e record;
    recipient record;
    next_level integer;
    inserted integer;
    reminders integer := 0;
    escalations integer := 0;
    notices integer := 0;
    today date :=
        (now() AT TIME ZONE 'Asia/Kuala_Lumpur')::date;
    day_start timestamptz;
    day_end timestamptz;
BEGIN
    IF NOT pg_catalog.pg_try_advisory_xact_lock(
        pg_catalog.hashtextextended(
            'aepm:deadline-server-v2', 0
        )
    ) THEN
        RETURN QUERY SELECT 0, 0, 0;
        RETURN;
    END IF;
    day_start :=
        today::timestamp
        AT TIME ZONE 'Asia/Kuala_Lumpur';
    day_end :=
        (today + 1)::timestamp
        AT TIME ZONE 'Asia/Kuala_Lumpur';
    FOR t IN
        SELECT task.*
        FROM public.aepm_member_deadline_rows() task
        WHERE task.due_date IS NOT NULL
          AND task.completion_date IS NULL
          AND lower(coalesce(task.task_status, ''))
              NOT IN ('completed', 'cancelled', 'canceled', 'rejected')
        ORDER BY task.task_id, task.assigned_employee_id
    LOOP

        -- Lock and re-read to avoid processing a stale completion or deadline.
        PERFORM 1 FROM public.task_tbl base
        WHERE base.task_id = t.task_id FOR UPDATE;
        IF t.assignment_id IS NOT NULL THEN
            PERFORM 1 FROM public.task_assignment_tbl a
            WHERE a.assignment_id = t.assignment_id FOR UPDATE;
        END IF;
        SELECT fresh.* INTO t
        FROM public.aepm_member_deadline_rows() fresh
        WHERE fresh.task_id = t.task_id
          AND fresh.assigned_employee_id = t.assigned_employee_id;
        IF NOT FOUND THEN
            CONTINUE;
        END IF;
        IF t.due_date IS NULL OR t.completion_date IS NOT NULL
           OR lower(coalesce(t.task_status, '')) IN
              ('completed', 'cancelled', 'canceled', 'rejected') THEN
            CONTINUE;
        END IF;
        -- Preserve Due Today Reminder.
        IF t.due_date >= day_start
           AND t.due_date < day_end
           AND NOT EXISTS (
               SELECT 1
               FROM public.notification_tbl n
               WHERE n.recipient_id =
                     t.assigned_employee_id
                 AND n.related_task_id = t.task_id
                 AND n.notification_type =
                     'Due Today Reminder'
                 AND n.created_at >= day_start
                 AND n.created_at < day_end
           )
        THEN
            INSERT INTO public.notification_tbl (
                recipient_id,
                title,
                message,
                notification_type,
                related_task_id,
                event_key,
                is_read
            )
            VALUES (
                t.assigned_employee_id,
                'Task Due Today',
                'Your task "'
                    || coalesce(
                        t.task_title, 'Assigned task'
                    )
                    || '" is due today. '
                    || 'Please complete it before the deadline.',
                'Due Today Reminder',
                t.task_id,
                'due-today:'
                    || t.task_id::text
                    || ':'
                    || today::text
                    || CASE WHEN t.assignment_id IS NOT NULL
                            THEN ':' || t.assigned_employee_id::text ELSE '' END,
                false
            )
            ON CONFLICT (event_key) DO NOTHING;
            GET DIAGNOSTICS inserted = ROW_COUNT;
            reminders := reminders + inserted;
        END IF;
        -- Escalation applies only after the deadline.
        IF t.due_date >= now() THEN
            CONTINUE;
        END IF;
        -- Use existing escalation history,
        -- including records previously created by Java.
        SELECT history.*
        INTO h
        FROM public.task_escalation_tbl history
        WHERE history.task_id = t.task_id
              AND history.employee_id = t.assigned_employee_id
        ORDER BY
            history.current_level DESC,
            history.escalation_id DESC
        LIMIT 1;
        IF NOT FOUND THEN
            next_level := 1;
        ELSE
            -- Wait for the previous Manager decision.
            IF lower(h.status) <> 'resolved' THEN
                CONTINUE;
            END IF;
            IF h.current_level = 1 THEN
                -- Rejected extensions do not advance
                -- automatically to Level 2.
                IF h.manager_decision
                       IS DISTINCT FROM 'Approved'
                   OR h.new_deadline IS NULL
                   OR h.new_deadline
                       IS DISTINCT FROM t.due_date
                THEN
                    CONTINUE;
                END IF;
                next_level := 2;
            ELSIF h.current_level = 2 THEN
                -- Level 3: 48 hours after Level 2 decision.
                IF h.previous_deadline IS DISTINCT FROM t.due_date
                   OR h.decided_at IS NULL
                   OR now() <
                      h.decided_at + interval '48 hours'
                THEN
                    CONTINUE;
                END IF;
                next_level := 3;
            ELSE
                -- Stop after Level 3.
                CONTINUE;
            END IF;
        END IF;
        -- Levels 1 and 2 must represent distinct deadlines.
        -- Level 3 intentionally uses the same overdue deadline.
        IF next_level <> 3 AND EXISTS (
            SELECT 1
            FROM public.task_escalation_tbl history
            WHERE history.task_id = t.task_id
              AND history.employee_id = t.assigned_employee_id
              AND history.previous_deadline = t.due_date
        ) THEN
            CONTINUE;
        END IF;
        SELECT rule.*
        INTO r
        FROM public.escalation_rule_tbl rule
        WHERE rule.escalation_level = next_level
          AND rule.missed_deadline_count = next_level
          AND lower(rule.status) = 'active'
          AND rule.action_type =
              CASE next_level
                  WHEN 1 THEN 'Deadline Extension'
                  WHEN 2 THEN 'Reduce Complexity'
                  WHEN 3 THEN 'Performance Alert'
              END
        ORDER BY rule.rule_id
        LIMIT 1;
        IF NOT FOUND THEN
            CONTINUE;
        END IF;
        -- Create the escalation only.
        -- This function never changes task due_date.
        INSERT INTO public.task_escalation_tbl (
            task_id,
            employee_id,
            rule_id,
            current_level,
            missed_deadline_count,
            previous_deadline,
            reason,
            status
        )
        VALUES (
            t.task_id,
            t.assigned_employee_id,
            r.rule_id,
            next_level,
            next_level,
            t.due_date,
            CASE next_level
                WHEN 1 THEN
                    'Missed deadline: manager extension decision required.'
                WHEN 2 THEN
                    'Approved extended deadline missed: manager review required.'
                ELSE
                    'Still overdue 48 hours after Level 2 decision.'
            END,
            'Active'
        )
        ON CONFLICT DO NOTHING;
        GET DIAGNOSTICS inserted = ROW_COUNT;
        escalations := escalations + inserted;
    END LOOP;
    -- Send notifications for new active cases.
    -- Also recover missing notifications from existing cases.
    FOR e IN
        SELECT
            history.*,
            task.task_title,
            task.employee_label,
            task.assigned_employee_id,
            employee.manager_id
        FROM public.task_escalation_tbl history
        JOIN public.aepm_member_deadline_rows() task
          ON task.task_id = history.task_id
         AND task.assigned_employee_id = history.employee_id
        JOIN public.user_tbl employee
          ON employee.user_id = task.assigned_employee_id
        WHERE lower(history.status) = 'active'
          AND history.current_level BETWEEN 1 AND 3
          AND task.due_date < now()
          AND history.previous_deadline = task.due_date
          AND task.completion_date IS NULL
          AND lower(coalesce(task.task_status, ''))
              NOT IN ('completed', 'cancelled', 'canceled', 'rejected')
        ORDER BY history.escalation_id
    LOOP
        FOR recipient IN
            -- Employee.
            SELECT
                e.assigned_employee_id AS id,
                'escalation:employee:'
                    || e.escalation_id::text AS event_key
            UNION ALL
            -- Current direct Manager.
            SELECT
                e.manager_id,
                'escalation:manager:'
                    || e.manager_id::text
                    || ':'
                    || e.escalation_id::text
            WHERE e.manager_id IS NOT NULL
            UNION ALL
            -- Active Administrators for Level 3.
            SELECT
                admin.user_id,
                'escalation:admin:'
                    || admin.user_id::text
                    || ':'
                    || e.escalation_id::text
            FROM public.user_tbl admin
            WHERE e.current_level = 3
              AND admin.role_id = 1
              AND admin.account_status = 'Active'
        LOOP
            INSERT INTO public.notification_tbl (
                recipient_id,
                title,
                message,
                notification_type,
                related_task_id,
                related_escalation_id,
                event_key,
                is_read
            )
            VALUES (
                recipient.id,
                CASE
                    WHEN e.current_level = 3 THEN
                        'Level 3 - Employee Performance Risk'
                    ELSE
                        'Task Deadline Missed'
                END,
                'Task "'
                    || coalesce(
                        e.task_title, 'Assigned task'
                    )
                    || '" (Employee: ' || e.employee_label || '): '
                    || CASE e.current_level
                        WHEN 1 THEN
                            'Manager approval is required for a deadline extension.'
                        WHEN 2 THEN
                            'The extended deadline was missed. Manager review is required.'
                        ELSE
                            'The task remains overdue 48 hours after the Level 2 decision.'
                       END,
                'Deadline Escalation',
                e.task_id,
                e.escalation_id,
                recipient.event_key,
                false
            )
            ON CONFLICT (event_key) DO NOTHING;
            GET DIAGNOSTICS inserted = ROW_COUNT;
            notices := notices + inserted;
        END LOOP;
    END LOOP;
    RETURN QUERY
    SELECT reminders, escalations, notices;
END $$;


ALTER FUNCTION "public"."process_aepm_deadlines"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."process_scheduled_announcements"() RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
DECLARE
    v_job record;
    v_file jsonb;
    v_metadata jsonb;
    v_requested uuid[];
    v_recipients uuid[];
    v_sent integer := 0;
    v_failed integer := 0;
    v_sent_at timestamptz;
    v_error text;
BEGIN
    -- Lock each due announcement so concurrent runs cannot send it twice.
    FOR v_job IN
        SELECT s.*
        FROM public.scheduled_announcement_tbl AS s
        WHERE s.status = 'Pending'
          AND s.scheduled_at <= now()
        ORDER BY s.scheduled_at, s.schedule_id
        LIMIT 20
        FOR UPDATE SKIP LOCKED
    LOOP
        BEGIN
            -- The creator must still be an active administrator.
            PERFORM 1
            FROM public.user_tbl AS u
            WHERE u.user_id = v_job.created_by
              AND u.role_id = 1
              AND u.account_status = 'Active'
            FOR SHARE;

            IF NOT FOUND THEN
                RAISE EXCEPTION
                    'The announcement creator is no longer an active administrator.';
            END IF;

            -- Use the same announcement lock as manual sending.
            PERFORM pg_catalog.pg_advisory_xact_lock(
                pg_catalog.hashtextextended(v_job.schedule_id::text, 0)
            );

            IF EXISTS (
                SELECT 1
                FROM public.system_announcement_tbl AS a
                WHERE a.announcement_id = v_job.schedule_id
            ) THEN
                RAISE EXCEPTION
                    'This schedule ID already belongs to a sent announcement.';
            END IF;

            SELECT COALESCE(
                array_agg(DISTINCT x.recipient_id ORDER BY x.recipient_id),
                ARRAY[]::uuid[]
            )
            INTO v_requested
            FROM unnest(v_job.requested_recipient_ids)
                AS x(recipient_id);

            -- Resolve active recipients at the time of sending.
            SELECT COALESCE(
                array_agg(r.user_id ORDER BY r.user_id),
                ARRAY[]::uuid[]
            )
            INTO v_recipients
            FROM (
                SELECT u.user_id
                FROM public.user_tbl AS u
                WHERE u.account_status = 'Active'
                  AND u.role_id IN (2, 3)
                  AND (
                      (v_job.audience = 'Managers' AND u.role_id = 2)
                      OR
                      (v_job.audience = 'Employees' AND u.role_id = 3)
                      OR
                      v_job.audience = 'Both'
                      OR
                      (
                          v_job.audience = 'Selected'
                          AND u.user_id = ANY(v_requested)
                      )
                  )
                ORDER BY u.user_id
                FOR SHARE
            ) AS r;

            IF cardinality(v_recipients) = 0 THEN
                RAISE EXCEPTION 'No active recipients are available.';
            END IF;

            IF v_job.audience = 'Selected'
               AND cardinality(v_recipients)
                   <> cardinality(v_requested) THEN
                RAISE EXCEPTION
                    'One or more selected recipients are inactive or unavailable.';
            END IF;

            -- Verify uploaded files before publishing the announcement.
            FOR v_file IN
                SELECT value
                FROM jsonb_array_elements(v_job.attachments)
            LOOP
                IF jsonb_typeof(v_file) IS DISTINCT FROM 'object'
                   OR jsonb_typeof(v_file->'file_name')
                       IS DISTINCT FROM 'string'
                   OR jsonb_typeof(v_file->'storage_path')
                       IS DISTINCT FROM 'string'
                   OR jsonb_typeof(v_file->'mime_type')
                       IS DISTINCT FROM 'string'
                   OR jsonb_typeof(v_file->'file_size')
                       IS DISTINCT FROM 'number' THEN
                    RAISE EXCEPTION 'Invalid attachment metadata.';
                END IF;

                IF (v_file->>'storage_path') !~ (
                    '^' || v_job.created_by::text ||
                    '/' || v_job.schedule_id::text ||
                    '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-' ||
                    '[0-9a-f]{4}-[0-9a-f]{12}' ||
                    '[.](pdf|docx|xlsx|png|jpg|jpeg|txt)$'
                ) THEN
                    RAISE EXCEPTION
                        'An attachment does not belong to this scheduled announcement.';
                END IF;

                IF (v_file->>'file_size') !~ '^[0-9]+$' THEN
                    RAISE EXCEPTION 'Invalid attachment file size.';
                END IF;

                IF (v_file->>'file_size')::bigint
                    NOT BETWEEN 1 AND 10485760 THEN
                    RAISE EXCEPTION
                        'Attachment size must be between 1 byte and 10 MB.';
                END IF;

                SELECT o.metadata
                INTO v_metadata
                FROM storage.objects AS o
                WHERE o.bucket_id = 'announcement-attachments'
                  AND o.name = v_file->>'storage_path'
                FOR SHARE;

                IF NOT FOUND THEN
                    RAISE EXCEPTION
                        'An attachment is missing from storage.';
                END IF;

                IF (v_metadata->>'size')::bigint
                    IS DISTINCT FROM (v_file->>'file_size')::bigint THEN
                    RAISE EXCEPTION
                        'Attachment size does not match the uploaded file.';
                END IF;

                IF lower(trim(split_part(
                    v_metadata->>'mimetype', ';', 1
                ))) IS DISTINCT FROM lower(v_file->>'mime_type') THEN
                    RAISE EXCEPTION
                        'Attachment type does not match the uploaded file.';
                END IF;
            END LOOP;

            v_sent_at := clock_timestamp();

            INSERT INTO public.system_announcement_tbl (
                announcement_id,
                sender_id,
                subject,
                message,
                audience,
                requested_recipient_ids,
                recipient_ids,
                recipient_count,
                sent_at
            )
            VALUES (
                v_job.schedule_id,
                v_job.created_by,
                v_job.subject,
                v_job.message,
                v_job.audience,
                v_requested,
                v_recipients,
                cardinality(v_recipients),
                v_sent_at
            );

            INSERT INTO public.announcement_attachment_tbl (
                announcement_id,
                file_name,
                storage_path,
                mime_type,
                file_size,
                display_order
            )
            SELECT
                v_job.schedule_id,
                f.value->>'file_name',
                f.value->>'storage_path',
                f.value->>'mime_type',
                (f.value->>'file_size')::bigint,
                f.position::integer
            FROM jsonb_array_elements(v_job.attachments)
                WITH ORDINALITY AS f(value, position);

            INSERT INTO public.announcement_link_tbl (
                announcement_id,
                label,
                url,
                display_order
            )
            SELECT
                v_job.schedule_id,
                l.value->>'label',
                l.value->>'url',
                l.position::integer
            FROM jsonb_array_elements(v_job.links)
                WITH ORDINALITY AS l(value, position);

            INSERT INTO public.notification_tbl (
                recipient_id,
                title,
                message,
                notification_type,
                event_key,
                is_read,
                created_at
            )
            SELECT
                r.recipient_id,
                v_job.subject,
                v_job.message,
                'SYSTEM_ANNOUNCEMENT',
                'system_announcement:' ||
                    v_job.schedule_id::text || ':' ||
                    r.recipient_id::text,
                false,
                v_sent_at
            FROM unnest(v_recipients) AS r(recipient_id);

            UPDATE public.scheduled_announcement_tbl
            SET status = 'Sent',
                sent_at = v_sent_at,
                last_error = NULL,
                updated_at = v_sent_at
            WHERE schedule_id = v_job.schedule_id;

            v_sent := v_sent + 1;

        EXCEPTION WHEN OTHERS THEN
            -- Roll back this announcement's inserts, then record its failure.
            v_error := SQLERRM;

            UPDATE public.scheduled_announcement_tbl
            SET status = 'Failed',
                sent_at = NULL,
                last_error = left(v_error, 1000),
                updated_at = clock_timestamp()
            WHERE schedule_id = v_job.schedule_id;

            v_failed := v_failed + 1;
        END;
    END LOOP;

    RETURN jsonb_build_object(
        'sent', v_sent,
        'failed', v_failed
    );
END;
$_$;


ALTER FUNCTION "public"."process_scheduled_announcements"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."refresh_task_dependency_status"("p_task_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_has_active_dependency boolean;
    v_all_completed boolean;
BEGIN

    -- Check whether this task has any ACTIVE prerequisite rules
    SELECT EXISTS (
        SELECT 1
        FROM public.task_dependency_tbl d
        WHERE d.next_task_id = p_task_id
          AND d.rule_status = 'Active'
    )
    INTO v_has_active_dependency;


    -- No active dependency
    -- If task was Locked, return it to Pending
    IF NOT v_has_active_dependency THEN

        UPDATE public.task_tbl
        SET
            task_status = 'Pending',
            updated_at = now()
        WHERE task_id = p_task_id
          AND task_status = 'Locked';

        RETURN;

    END IF;


    -- Check whether ALL active prerequisite tasks are completed
    SELECT NOT EXISTS (
        SELECT 1
        FROM public.task_dependency_tbl d

        JOIN public.task_tbl prerequisite
          ON prerequisite.task_id = d.prerequisite_task_id

        WHERE d.next_task_id = p_task_id
          AND d.rule_status = 'Active'
          AND prerequisite.task_status <> 'Completed'
    )
    INTO v_all_completed;


    -- All prerequisites completed
    IF v_all_completed THEN

        UPDATE public.task_tbl
        SET
            task_status = 'Pending',
            updated_at = now()
        WHERE task_id = p_task_id
          AND task_status = 'Locked';


    -- Still waiting for prerequisite
    ELSE

        UPDATE public.task_tbl
        SET
            task_status = 'Locked',
            updated_at = now()
        WHERE task_id = p_task_id
          AND task_status IN (
              'Pending',
              'Locked'
          );

    END IF;

END;
$$;


ALTER FUNCTION "public"."refresh_task_dependency_status"("p_task_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."reschedule_system_announcement"("p_schedule_id" "uuid", "p_scheduled_at" timestamp with time zone, "p_expected_updated_at" timestamp with time zone) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_schedule public.scheduled_announcement_tbl%ROWTYPE;
BEGIN
    IF v_user_id IS NULL
       OR NOT COALESCE(
           public.can_manage_notification_settings(), false
       ) THEN
        RAISE EXCEPTION
            'Only active administrators can reschedule announcements.';
    END IF;

    IF p_scheduled_at IS NULL
       OR NOT isfinite(p_scheduled_at) THEN
        RAISE EXCEPTION 'A valid sending date and time is required.';
    END IF;

    IF p_expected_updated_at IS NULL THEN
        RAISE EXCEPTION
            'Refresh the schedule before changing its sending time.';
    END IF;

    -- Coordinate with cancellation and the background sender.
    SELECT *
    INTO v_schedule
    FROM public.scheduled_announcement_tbl
    WHERE schedule_id = p_schedule_id
      AND created_by = v_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Scheduled announcement not found.';
    END IF;

    IF v_schedule.status <> 'Pending' THEN
        RAISE EXCEPTION
            'Only pending announcements can be rescheduled. Current status: %',
            v_schedule.status;
    END IF;

    -- Safely confirm a repeated request for the already-saved time.
    IF v_schedule.scheduled_at = p_scheduled_at THEN
        RETURN jsonb_build_object(
            'schedule_id', v_schedule.schedule_id,
            'status', v_schedule.status,
            'scheduled_at', v_schedule.scheduled_at,
            'updated_at', v_schedule.updated_at,
            'already_applied', true
        );
    END IF;

    -- Prevent an outdated screen from overwriting a newer change.
    IF v_schedule.updated_at IS DISTINCT FROM p_expected_updated_at THEN
        RAISE EXCEPTION
            'This schedule has changed. Refresh and try again.';
    END IF;

    IF p_scheduled_at <= clock_timestamp() + interval '1 minute' THEN
        RAISE EXCEPTION
            'Choose a sending time at least one minute from now.';
    END IF;

    UPDATE public.scheduled_announcement_tbl
    SET scheduled_at = p_scheduled_at,
        updated_at = clock_timestamp()
    WHERE schedule_id = p_schedule_id
    RETURNING * INTO v_schedule;

    RETURN jsonb_build_object(
        'schedule_id', v_schedule.schedule_id,
        'status', v_schedule.status,
        'scheduled_at', v_schedule.scheduled_at,
        'updated_at', v_schedule.updated_at,
        'already_applied', false
    );
END;
$$;


ALTER FUNCTION "public"."reschedule_system_announcement"("p_schedule_id" "uuid", "p_scheduled_at" timestamp with time zone, "p_expected_updated_at" timestamp with time zone) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."run_aepm_automation"() RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    deadlines jsonb;
    reminders jsonb;
BEGIN
    SELECT to_jsonb(result)
    INTO deadlines
    FROM public.process_aepm_deadlines() result;

    reminders :=
        public.run_notification_reminder_rules();

    RETURN jsonb_build_object(
        'deadlines', deadlines,
        'rules', reminders
    );
END $$;


ALTER FUNCTION "public"."run_aepm_automation"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."run_notification_reminder_rules"() RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_rule record;
    v_template public.notification_template_tbl%ROWTYPE;
    v_task record;
    v_recipient record;
    v_now timestamptz := now();
    v_day_start timestamptz;
    v_task_name text;
    v_due_text text;
    v_title text;
    v_message text;
    v_key text;
    v_inserted integer;
    v_recipient_count integer;
    v_sent integer := 0;
    v_skipped integer := 0;
    v_failed integer := 0;
    v_errors jsonb := '[]'::jsonb;
BEGIN
    -- Only active administrators may execute the reminder workflow.
    IF session_user <> 'postgres' AND NOT coalesce(public.can_manage_notification_settings(), false) THEN
        RAISE EXCEPTION 'An active administrator account is required'
            USING ERRCODE = '42501';
    END IF;
    -- Prevent simultaneous scheduler runs from processing the same batch.
    IF NOT pg_catalog.pg_try_advisory_xact_lock(
        pg_catalog.hashtextextended('aepm:notification-reminder-rules', 0)
    ) THEN
        RETURN jsonb_build_object(
            'sent', 0,
            'skipped', 0,
            'failed', 0,
            'busy', true,
            'errors', '[]'::jsonb
        );
    END IF;
    v_day_start :=
        date_trunc('day', v_now AT TIME ZONE 'Asia/Kuala_Lumpur')
        AT TIME ZONE 'Asia/Kuala_Lumpur';
    FOR v_rule IN
        SELECT r.*
        FROM public.notification_rule_tbl r
        WHERE r.event_type = 'TASK_DUE_SOON'
          AND r.status = 'Active'
        ORDER BY r.notification_rule_id
        FOR SHARE OF r
    LOOP
        -- Validate saved configuration again on the server.
        IF v_rule.send_before_hours IS NULL
           OR v_rule.send_before_hours NOT BETWEEN 1 AND 720
           OR v_rule.recipient_role IS NULL
           OR v_rule.recipient_role NOT IN ('Employee', 'Manager', 'Both')
        THEN
            v_failed := v_failed + 1;
            IF jsonb_array_length(v_errors) < 20 THEN
                v_errors := v_errors || jsonb_build_array(
                    jsonb_build_object(
                        'rule_id', v_rule.notification_rule_id,
                        'reason', 'Invalid reminder hours or recipient role'
                    )
                );
            END IF;
            CONTINUE;
        END IF;
        SELECT t.*
        INTO v_template
        FROM public.notification_template_tbl t
        WHERE t.template_id = v_rule.template_id
        FOR SHARE OF t;
        IF NOT FOUND THEN
            v_failed := v_failed + 1;
            IF jsonb_array_length(v_errors) < 20 THEN
                v_errors := v_errors || jsonb_build_array(
                    jsonb_build_object(
                        'rule_id', v_rule.notification_rule_id,
                        'reason', 'Template is missing'
                    )
                );
            END IF;
            CONTINUE;
        END IF;
        IF v_template.status <> 'Active' THEN
            v_skipped := v_skipped + 1;
            CONTINUE;
        END IF;
        IF v_template.notification_type <> 'TASK_REMINDER'
           OR btrim(v_template.title_template) = ''
           OR btrim(v_template.message_template) = ''
           OR replace(
                replace(
                    v_template.title_template || ' '
                        || v_template.message_template,
                    '{task_name}', ''
                ),
                '{due_at}', ''
              ) ~ '\{[^{}]+\}'
        THEN
            v_failed := v_failed + 1;
            IF jsonb_array_length(v_errors) < 20 THEN
                v_errors := v_errors || jsonb_build_array(
                    jsonb_build_object(
                        'rule_id', v_rule.notification_rule_id,
                        'reason',
                        'Use TASK_REMINDER with non-empty text and only {task_name} / {due_at} placeholders'
                    )
                );
            END IF;
            CONTINUE;
        END IF;
        -- Process incomplete tasks that have entered the reminder window.
        -- Already overdue tasks remain the escalation workflow's responsibility.
        FOR v_task IN
            SELECT t.*
            FROM public.aepm_member_deadline_rows() t
            WHERE t.due_date > v_now
              AND t.due_date <=
                    v_now + make_interval(hours => v_rule.send_before_hours)
              AND t.completion_date IS NULL
              AND lower(btrim(COALESCE(t.task_status, '')))
                    NOT IN ('completed', 'cancelled', 'canceled', 'rejected')
            ORDER BY t.task_id, t.assigned_employee_id
        LOOP

        -- Lock and re-read to avoid processing a stale completion or deadline.
        PERFORM 1 FROM public.task_tbl base
        WHERE base.task_id = v_task.task_id FOR UPDATE;
        IF v_task.assignment_id IS NOT NULL THEN
            PERFORM 1 FROM public.task_assignment_tbl a
            WHERE a.assignment_id = v_task.assignment_id FOR UPDATE;
        END IF;
        SELECT fresh.* INTO v_task
        FROM public.aepm_member_deadline_rows() fresh
        WHERE fresh.task_id = v_task.task_id
          AND fresh.assigned_employee_id = v_task.assigned_employee_id;
        IF NOT FOUND THEN
            CONTINUE;
        END IF;
        IF v_task.due_date IS NULL OR v_task.completion_date IS NOT NULL
           OR lower(coalesce(v_task.task_status, '')) IN
              ('completed', 'cancelled', 'canceled', 'rejected') THEN
            CONTINUE;
        END IF;

            IF v_task.due_date <= v_now OR v_task.due_date >
               v_now + make_interval(hours => v_rule.send_before_hours) THEN
                CONTINUE;
            END IF;
            v_task_name := COALESCE(
                NULLIF(btrim(to_jsonb(v_task)->>'task_title'), ''),
                NULLIF(btrim(to_jsonb(v_task)->>'task_name'), ''),
                'Assigned task'
            );
            IF v_task.assignment_id IS NOT NULL THEN
                v_task_name := v_task_name || ' (Employee: '
                    || v_task.employee_label || ')';
            END IF;
            v_due_text := to_char(
                v_task.due_date AT TIME ZONE 'Asia/Kuala_Lumpur',
                'DD Mon YYYY HH24:MI'
            ) || ' MYT';
            -- Substitute task name last so braces in task names stay literal.
            v_title := btrim(replace(
                replace(v_template.title_template, '{due_at}', v_due_text),
                '{task_name}', v_task_name
            ));
            v_message := btrim(replace(
                replace(v_template.message_template, '{due_at}', v_due_text),
                '{task_name}', v_task_name
            ));
            IF char_length(v_title) NOT BETWEEN 1 AND 150
               OR char_length(v_message) NOT BETWEEN 1 AND 10000 THEN
                v_failed := v_failed + 1;
                IF jsonb_array_length(v_errors) < 20 THEN
                    v_errors := v_errors || jsonb_build_array(
                        jsonb_build_object(
                            'rule_id', v_rule.notification_rule_id,
                            'task_id', v_task.task_id,
                            'reason', 'Rendered title or message exceeds its length limit'
                        )
                    );
                END IF;
                CONTINUE;
            END IF;
            v_recipient_count := 0;
            FOR v_recipient IN
                SELECT u.user_id
                FROM public.user_tbl u
                WHERE u.account_status = 'Active'
                  AND (
                      (
                          v_rule.recipient_role IN ('Employee', 'Both')
                          AND u.role_id = 3
                          AND u.user_id = v_task.assigned_employee_id
                      )
                      OR
                      (
                          v_rule.recipient_role IN ('Manager', 'Both')
                          AND u.role_id = 2
                          AND u.user_id = v_task.assigned_by
                      )
                  )
                ORDER BY u.user_id
                FOR SHARE OF u
            LOOP
                v_recipient_count := v_recipient_count + 1;
                -- Avoid re-sending an old due-today reminder during migration.
                IF EXISTS (
                    SELECT 1
                    FROM public.notification_tbl n
                    WHERE n.recipient_id = v_recipient.user_id
                      AND n.related_task_id = v_task.task_id
                      AND n.notification_type = 'Due Today Reminder'
                      AND n.created_at >= v_day_start
                      AND n.created_at <
                            v_day_start + interval '1 day'
                ) THEN
                    v_skipped := v_skipped + 1;
                    CONTINUE;
                END IF;
                -- One reminder per rule, task, deadline and recipient.
                -- Changing the deadline permits a new reminder.
                v_key :=
                    'rule-reminder:'
                    || v_rule.notification_rule_id::text
                    || ':' || v_task.task_id::text
                    || ':' || extract(epoch FROM v_task.due_date)::text
                    || ':' || v_recipient.user_id::text
                    || CASE WHEN v_task.assignment_id IS NOT NULL
                            THEN ':member:' || v_task.assigned_employee_id::text
                            ELSE '' END;
                INSERT INTO public.notification_tbl (
                    recipient_id,
                    title,
                    message,
                    notification_type,
                    related_task_id,
                    event_key,
                    is_read
                )
                VALUES (
                    v_recipient.user_id,
                    v_title,
                    v_message,
                    'TASK_REMINDER',
                    v_task.task_id,
                    v_key,
                    false
                )
                ON CONFLICT (event_key) DO NOTHING;
                GET DIAGNOSTICS v_inserted = ROW_COUNT;
                IF v_inserted = 1 THEN
                    v_sent := v_sent + 1;
                ELSE
                    v_skipped := v_skipped + 1;
                END IF;
            END LOOP;
            IF v_recipient_count = 0 THEN
                v_skipped := v_skipped + 1;
            END IF;
        END LOOP;
    END LOOP;
    RETURN jsonb_build_object(
        'sent', v_sent,
        'skipped', v_skipped,
        'failed', v_failed,
        'busy', false,
        'errors', v_errors
    );
END;
$$;


ALTER FUNCTION "public"."run_notification_reminder_rules"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."schedule_system_announcement"("p_schedule_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_scheduled_at" timestamp with time zone, "p_attachments" "jsonb" DEFAULT '[]'::"jsonb", "p_links" "jsonb" DEFAULT '[]'::"jsonb") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
DECLARE
    v_user_id uuid := auth.uid();
    v_subject text := btrim(p_subject);
    v_message text := btrim(p_message);
    v_requested uuid[];
    v_valid_count integer;
    v_existing public.scheduled_announcement_tbl%ROWTYPE;
    v_item jsonb;
    v_metadata jsonb;
    v_paths text[] := ARRAY[]::text[];
BEGIN
    IF v_user_id IS NULL
       OR NOT COALESCE(
           public.can_manage_notification_settings(), false
       ) THEN
        RAISE EXCEPTION
            'Only active administrators can schedule announcements.';
    END IF;

    IF p_schedule_id IS NULL THEN
        RAISE EXCEPTION 'A schedule ID is required.';
    END IF;

    IF v_subject IS NULL
       OR char_length(v_subject) NOT BETWEEN 1 AND 150 THEN
        RAISE EXCEPTION 'Subject must contain 1–150 characters.';
    END IF;

    IF v_message IS NULL
       OR char_length(v_message) NOT BETWEEN 1 AND 10000 THEN
        RAISE EXCEPTION 'Message must contain 1–10000 characters.';
    END IF;

    IF p_audience IS NULL
       OR p_audience NOT IN (
           'Managers', 'Employees', 'Both', 'Selected'
       ) THEN
        RAISE EXCEPTION 'Invalid audience.';
    END IF;

    IF array_position(p_recipient_ids, NULL::uuid) IS NOT NULL THEN
        RAISE EXCEPTION 'Recipient IDs cannot contain null values.';
    END IF;

    SELECT COALESCE(
        array_agg(DISTINCT r.id ORDER BY r.id),
        ARRAY[]::uuid[]
    )
    INTO v_requested
    FROM unnest(
        COALESCE(p_recipient_ids, ARRAY[]::uuid[])
    ) AS r(id);

    IF p_audience = 'Selected'
       AND cardinality(v_requested) = 0 THEN
        RAISE EXCEPTION 'Select at least one recipient.';
    END IF;

    IF p_audience <> 'Selected'
       AND cardinality(v_requested) > 0 THEN
        RAISE EXCEPTION
            'Recipient IDs must be empty for a group audience.';
    END IF;

    IF jsonb_typeof(p_attachments) IS DISTINCT FROM 'array'
       OR jsonb_typeof(p_links) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Attachments and links must be arrays.';
    END IF;

    IF jsonb_array_length(p_attachments) > 5
       OR jsonb_array_length(p_links) > 5 THEN
        RAISE EXCEPTION
            'An announcement supports up to 5 attachments and 5 links.';
    END IF;

    -- A retry with the same ID must not create another schedule.
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(p_schedule_id::text, 0)
    );

    SELECT *
    INTO v_existing
    FROM public.scheduled_announcement_tbl
    WHERE schedule_id = p_schedule_id;

    IF FOUND THEN
        IF v_existing.created_by IS DISTINCT FROM v_user_id
           OR v_existing.subject IS DISTINCT FROM v_subject
           OR v_existing.message IS DISTINCT FROM v_message
           OR v_existing.audience IS DISTINCT FROM p_audience
           OR v_existing.requested_recipient_ids
               IS DISTINCT FROM v_requested
           OR v_existing.scheduled_at IS DISTINCT FROM p_scheduled_at
           OR v_existing.attachments IS DISTINCT FROM p_attachments
           OR v_existing.links IS DISTINCT FROM p_links THEN
            RAISE EXCEPTION
                'This schedule ID is already used for different content.';
        END IF;

        RETURN jsonb_build_object(
            'schedule_id', v_existing.schedule_id,
            'status', v_existing.status,
            'scheduled_at', v_existing.scheduled_at,
            'already_scheduled', true
        );
    END IF;

    IF p_scheduled_at IS NULL
       OR NOT isfinite(p_scheduled_at)
       OR p_scheduled_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Choose a future sending date and time.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.system_announcement_tbl
        WHERE announcement_id = p_schedule_id
    ) THEN
        RAISE EXCEPTION
            'This ID already belongs to a sent announcement.';
    END IF;

    SELECT count(*)
    INTO v_valid_count
    FROM public.user_tbl AS u
    WHERE u.account_status = 'Active'
      AND u.role_id IN (2, 3)
      AND (
          (p_audience = 'Managers' AND u.role_id = 2)
          OR (p_audience = 'Employees' AND u.role_id = 3)
          OR p_audience = 'Both'
          OR (
              p_audience = 'Selected'
              AND u.user_id = ANY(v_requested)
          )
      );

    IF v_valid_count = 0 THEN
        RAISE EXCEPTION 'No active recipients are available.';
    END IF;

    IF p_audience = 'Selected'
       AND v_valid_count <> cardinality(v_requested) THEN
        RAISE EXCEPTION
            'One or more selected recipients are unavailable.';
    END IF;

    FOR v_item IN
        SELECT value FROM jsonb_array_elements(p_attachments)
    LOOP
        IF jsonb_typeof(v_item) IS DISTINCT FROM 'object'
           OR jsonb_typeof(v_item->'file_name')
               IS DISTINCT FROM 'string'
           OR jsonb_typeof(v_item->'storage_path')
               IS DISTINCT FROM 'string'
           OR jsonb_typeof(v_item->'mime_type')
               IS DISTINCT FROM 'string'
           OR jsonb_typeof(v_item->'file_size')
               IS DISTINCT FROM 'number' THEN
            RAISE EXCEPTION 'Invalid attachment metadata.';
        END IF;

        IF char_length(btrim(v_item->>'file_name'))
               NOT BETWEEN 1 AND 255
           OR (v_item->>'file_name') ~ '[[:cntrl:]/]'
           OR strpos(v_item->>'file_name', chr(92)) > 0 THEN
            RAISE EXCEPTION 'Invalid attachment filename.';
        END IF;

        IF (v_item->>'mime_type') NOT IN (
            'application/pdf',
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'image/png',
            'image/jpeg',
            'text/plain'
        ) THEN
            RAISE EXCEPTION 'Unsupported attachment type.';
        END IF;

        IF (v_item->>'file_size') !~ '^[0-9]+$' THEN
            RAISE EXCEPTION 'Invalid attachment size.';
        END IF;

        IF (v_item->>'file_size')::bigint
               NOT BETWEEN 1 AND 10485760 THEN
            RAISE EXCEPTION 'Each attachment must be 10 MB or smaller.';
        END IF;

        IF (v_item->>'storage_path') !~ (
            '^' || v_user_id::text ||
            '/' || p_schedule_id::text ||
            '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-' ||
            '[0-9a-f]{4}-[0-9a-f]{12}' ||
            '[.](pdf|docx|xlsx|png|jpg|jpeg|txt)$'
        ) THEN
            RAISE EXCEPTION
                'Attachment does not belong to this announcement.';
        END IF;

        IF (v_item->>'storage_path') = ANY(v_paths) THEN
            RAISE EXCEPTION 'Duplicate attachment.';
        END IF;

        v_paths := array_append(
            v_paths, v_item->>'storage_path'
        );

        SELECT o.metadata
        INTO v_metadata
        FROM storage.objects AS o
        WHERE o.bucket_id = 'announcement-attachments'
          AND o.name = v_item->>'storage_path'
        FOR SHARE;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'An attachment has not been uploaded successfully.';
        END IF;

        IF (v_metadata->>'size')::bigint
               IS DISTINCT FROM (v_item->>'file_size')::bigint
           OR lower(trim(split_part(
               v_metadata->>'mimetype', ';', 1
           ))) IS DISTINCT FROM lower(v_item->>'mime_type') THEN
            RAISE EXCEPTION
                'Attachment metadata does not match the uploaded file.';
        END IF;
    END LOOP;

    FOR v_item IN
        SELECT value FROM jsonb_array_elements(p_links)
    LOOP
        IF jsonb_typeof(v_item) IS DISTINCT FROM 'object'
           OR jsonb_typeof(v_item->'label')
               IS DISTINCT FROM 'string'
           OR jsonb_typeof(v_item->'url')
               IS DISTINCT FROM 'string' THEN
            RAISE EXCEPTION 'Invalid link metadata.';
        END IF;

        IF char_length(btrim(v_item->>'label'))
               NOT BETWEEN 1 AND 150
           OR (v_item->>'label') ~ '[[:cntrl:]]' THEN
            RAISE EXCEPTION 'Link label must contain 1–150 characters.';
        END IF;

        IF char_length(v_item->>'url') NOT BETWEEN 1 AND 2048
           OR (v_item->>'url') ~ '[[:cntrl:]]'
           OR (v_item->>'url') !~*
               '^https?://[^/?#[:space:]@]+([/?#][^[:space:]]*)?$' THEN
            RAISE EXCEPTION 'Enter a valid HTTP or HTTPS link.';
        END IF;
    END LOOP;

    INSERT INTO public.scheduled_announcement_tbl (
        schedule_id,
        created_by,
        subject,
        message,
        audience,
        requested_recipient_ids,
        attachments,
        links,
        scheduled_at,
        status
    )
    VALUES (
        p_schedule_id,
        v_user_id,
        v_subject,
        v_message,
        p_audience,
        v_requested,
        p_attachments,
        p_links,
        p_scheduled_at,
        'Pending'
    );

    RETURN jsonb_build_object(
        'schedule_id', p_schedule_id,
        'status', 'Pending',
        'scheduled_at', p_scheduled_at,
        'already_scheduled', false
    );
END;
$_$;


ALTER FUNCTION "public"."schedule_system_announcement"("p_schedule_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_scheduled_at" timestamp with time zone, "p_attachments" "jsonb", "p_links" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."send_system_announcement"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[] DEFAULT '{}'::"uuid"[]) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_sender uuid := auth.uid();
    v_subject text := btrim(p_subject);
    v_message text := btrim(p_message);
    v_requested uuid[];
    v_recipients uuid[];
    v_existing public.system_announcement_tbl%ROWTYPE;
    v_sent_at timestamptz;
    v_count integer;
BEGIN
    -- Check authorization in the database, not only in Java.
    IF v_sender IS NULL
       OR NOT COALESCE(public.is_admin(), false)
       OR NOT EXISTS (
           SELECT 1
           FROM public.user_tbl
           WHERE user_id = v_sender
             AND role_id = 1
             AND account_status = 'Active'
       ) THEN
        RAISE EXCEPTION 'Only an active administrator can send announcements'
            USING ERRCODE = '42501';
    END IF;

    IF p_announcement_id IS NULL THEN
        RAISE EXCEPTION 'Announcement request ID is required';
    END IF;

    IF v_subject IS NULL
       OR char_length(v_subject) NOT BETWEEN 1 AND 150 THEN
        RAISE EXCEPTION 'Subject must contain 1 to 150 characters';
    END IF;

    IF v_message IS NULL
       OR char_length(v_message) NOT BETWEEN 1 AND 10000 THEN
        RAISE EXCEPTION 'Message must contain 1 to 10000 characters';
    END IF;

    IF p_audience IS NULL
       OR p_audience NOT IN ('Managers', 'Employees', 'Both', 'Selected') THEN
        RAISE EXCEPTION 'Invalid recipient audience';
    END IF;

    IF array_position(p_recipient_ids, NULL::uuid) IS NOT NULL THEN
        RAISE EXCEPTION 'Recipient list contains an invalid value';
    END IF;

    -- Canonical ordering makes retries with the same recipients comparable.
    SELECT COALESCE(array_agg(x.id ORDER BY x.id), '{}'::uuid[])
    INTO v_requested
    FROM (
        SELECT DISTINCT unnest(
            COALESCE(p_recipient_ids, '{}'::uuid[])
        ) AS id
    ) x;

    IF p_audience = 'Selected' AND cardinality(v_requested) = 0 THEN
        RAISE EXCEPTION 'Select at least one recipient';
    END IF;

    IF p_audience <> 'Selected' AND cardinality(v_requested) > 0 THEN
        RAISE EXCEPTION 'Individual recipients are only allowed for Selected audience';
    END IF;

    -- Serialize attempts using the same request ID.
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(p_announcement_id::text, 0)
    );

    SELECT *
    INTO v_existing
    FROM public.system_announcement_tbl
    WHERE announcement_id = p_announcement_id;

    IF FOUND THEN
        IF v_existing.sender_id IS DISTINCT FROM v_sender
           OR v_existing.subject IS DISTINCT FROM v_subject
           OR v_existing.message IS DISTINCT FROM v_message
           OR v_existing.audience IS DISTINCT FROM p_audience
           OR v_existing.requested_recipient_ids
                IS DISTINCT FROM v_requested THEN
            RAISE EXCEPTION 'This request ID belongs to a different announcement';
        END IF;

        RETURN jsonb_build_object(
            'announcement_id', v_existing.announcement_id,
            'recipient_count', v_existing.recipient_count,
            'sent_at', v_existing.sent_at,
            'already_sent', true
        );
    END IF;

    -- Resolve eligible recipients when the announcement is first sent.
    SELECT COALESCE(
        array_agg(u.user_id ORDER BY u.user_id),
        '{}'::uuid[]
    )
    INTO v_recipients
    FROM public.user_tbl u
    WHERE u.account_status = 'Active'
      AND (
          (p_audience = 'Managers' AND u.role_id = 2)
          OR (p_audience = 'Employees' AND u.role_id = 3)
          OR (p_audience = 'Both' AND u.role_id IN (2, 3))
          OR (
              p_audience = 'Selected'
              AND u.role_id IN (2, 3)
              AND u.user_id = ANY(v_requested)
          )
      );

    IF p_audience = 'Selected'
       AND cardinality(v_recipients) <> cardinality(v_requested) THEN
        RAISE EXCEPTION 'Some selected recipients are unavailable or inactive';
    END IF;

    v_count := cardinality(v_recipients);

    IF v_count = 0 THEN
        RAISE EXCEPTION 'No active recipients match the selected audience';
    END IF;

    INSERT INTO public.system_announcement_tbl (
        announcement_id,
        sender_id,
        subject,
        message,
        audience,
        requested_recipient_ids,
        recipient_ids,
        recipient_count
    )
    VALUES (
        p_announcement_id,
        v_sender,
        v_subject,
        v_message,
        p_audience,
        v_requested,
        v_recipients,
        v_count
    )
    RETURNING sent_at INTO v_sent_at;

    INSERT INTO public.notification_tbl (
        recipient_id,
        title,
        message,
        notification_type,
        event_key,
        is_read
    )
    SELECT
        recipient.id,
        v_subject,
        v_message,
        'SYSTEM_ANNOUNCEMENT',
        'system_announcement:'
            || p_announcement_id::text
            || ':' || recipient.id::text,
        false
    FROM unnest(v_recipients) AS recipient(id);

    RETURN jsonb_build_object(
        'announcement_id', p_announcement_id,
        'recipient_count', v_count,
        'sent_at', v_sent_at,
        'already_sent', false
    );
END;
$$;


ALTER FUNCTION "public"."send_system_announcement"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[]) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."send_system_announcement_v2"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_attachments" "jsonb", "p_links" "jsonb") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
DECLARE
    v_sender uuid := auth.uid();
    v_item jsonb;
    v_attachments jsonb := '[]'::jsonb;
    v_links jsonb := '[]'::jsonb;
    v_saved_attachments jsonb;
    v_saved_links jsonb;

    v_path text;
    v_name text;
    v_mime text;
    v_size bigint;
    v_url text;
    v_label text;

    v_metadata jsonb;
    v_result jsonb;
    v_exists boolean;
BEGIN
    -- 1. Database-side authorization.
    IF v_sender IS NULL
       OR NOT COALESCE(public.is_admin(), false)
       OR NOT EXISTS (
           SELECT 1
           FROM public.user_tbl
           WHERE user_id = v_sender
             AND role_id = 1
             AND account_status = 'Active'
       ) THEN
        RAISE EXCEPTION
            'Only an active administrator can send announcements'
            USING ERRCODE = '42501';
    END IF;

    IF p_announcement_id IS NULL THEN
        RAISE EXCEPTION 'Announcement request ID is required';
    END IF;

    -- Pass [] when there are no attachments or links.
    IF jsonb_typeof(p_attachments) IS DISTINCT FROM 'array'
       OR jsonb_typeof(p_links) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Attachments and links must be JSON arrays';
    END IF;

    IF jsonb_array_length(p_attachments) > 5 THEN
        RAISE EXCEPTION 'Maximum 5 attachments per announcement';
    END IF;

    IF jsonb_array_length(p_links) > 5 THEN
        RAISE EXCEPTION 'Maximum 5 links per announcement';
    END IF;

    -- 2. Validate and normalize attachment information.
    FOR v_item IN
        SELECT value
        FROM jsonb_array_elements(p_attachments)
    LOOP
        IF jsonb_typeof(v_item) IS DISTINCT FROM 'object'
           OR jsonb_typeof(v_item->'file_name')
                IS DISTINCT FROM 'string'
           OR jsonb_typeof(v_item->'storage_path')
                IS DISTINCT FROM 'string'
           OR jsonb_typeof(v_item->'mime_type')
                IS DISTINCT FROM 'string'
           OR jsonb_typeof(v_item->'file_size')
                IS DISTINCT FROM 'number' THEN
            RAISE EXCEPTION 'Invalid attachment information';
        END IF;

        v_name := btrim(v_item->>'file_name');
        v_path := v_item->>'storage_path';
        v_mime := lower(btrim(v_item->>'mime_type'));

        IF (v_item->>'file_size') !~ '^[0-9]+$' THEN
            RAISE EXCEPTION 'Attachment size must be a whole number';
        END IF;

        v_size := (v_item->>'file_size')::bigint;

        IF char_length(v_name) NOT BETWEEN 1 AND 255
           OR v_name ~ '[[:cntrl:]]'
           OR position('/' IN v_name) > 0
           OR position(chr(92) IN v_name) > 0 THEN
            RAISE EXCEPTION 'Invalid attachment file name';
        END IF;

        IF v_size NOT BETWEEN 1 AND 10485760 THEN
            RAISE EXCEPTION
                'Each attachment must be between 1 byte and 10 MB';
        END IF;

        IF v_mime NOT IN (
            'application/pdf',
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'image/png',
            'image/jpeg',
            'text/plain'
        ) THEN
            RAISE EXCEPTION 'Unsupported attachment type';
        END IF;

        -- Storage path:
        -- admin UUID / announcement UUID / random UUID.extension
        IF split_part(v_path, '/', 1) <> v_sender::text
           OR split_part(v_path, '/', 2) <> p_announcement_id::text
           OR cardinality(string_to_array(v_path, '/')) <> 3
           OR split_part(v_path, '/', 3) !~
              '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](pdf|docx|xlsx|png|jpg|jpeg|txt)$'
        THEN
            RAISE EXCEPTION 'Invalid attachment storage path';
        END IF;

        IF EXISTS (
            SELECT 1
            FROM jsonb_array_elements(v_attachments) item
            WHERE item->>'storage_path' = v_path
        ) THEN
            RAISE EXCEPTION 'The same attachment was added more than once';
        END IF;

        v_attachments := v_attachments || jsonb_build_array(
            jsonb_build_object(
                'file_name', v_name,
                'storage_path', v_path,
                'mime_type', v_mime,
                'file_size', v_size
            )
        );
    END LOOP;

    -- 3. Validate and normalize links.
    FOR v_item IN
        SELECT value
        FROM jsonb_array_elements(p_links)
    LOOP
        IF jsonb_typeof(v_item) IS DISTINCT FROM 'object'
           OR jsonb_typeof(v_item->'label')
                IS DISTINCT FROM 'string'
           OR jsonb_typeof(v_item->'url')
                IS DISTINCT FROM 'string' THEN
            RAISE EXCEPTION 'Invalid link information';
        END IF;

        v_label := btrim(v_item->>'label');
        v_url := btrim(v_item->>'url');

        IF char_length(v_label) NOT BETWEEN 1 AND 150
           OR v_label ~ '[[:cntrl:]]' THEN
            RAISE EXCEPTION 'Link label must contain 1 to 150 characters';
        END IF;

        IF char_length(v_url) NOT BETWEEN 1 AND 2048
           OR v_url !~*
              '^https?://[^/?#[:space:]@]+([/?#][^[:space:]]*)?$'
           OR v_url ~ '[[:cntrl:]]' THEN
            RAISE EXCEPTION 'Enter a valid HTTP or HTTPS link';
        END IF;

        v_links := v_links || jsonb_build_array(
            jsonb_build_object(
                'label', v_label,
                'url', v_url
            )
        );
    END LOOP;

    -- 4. Use the same lock as the original send function.
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(p_announcement_id::text, 0)
    );

    SELECT EXISTS (
        SELECT 1
        FROM public.system_announcement_tbl
        WHERE announcement_id = p_announcement_id
    )
    INTO v_exists;

    IF v_exists THEN
        -- Original function validates sender, subject, message and recipients.
        v_result := public.send_system_announcement(
            p_announcement_id,
            p_subject,
            p_message,
            p_audience,
            p_recipient_ids
        );

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'file_name', a.file_name,
                    'storage_path', a.storage_path,
                    'mime_type', a.mime_type,
                    'file_size', a.file_size
                )
                ORDER BY a.display_order
            ),
            '[]'::jsonb
        )
        INTO v_saved_attachments
        FROM public.announcement_attachment_tbl a
        WHERE a.announcement_id = p_announcement_id;

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'label', l.label,
                    'url', l.url
                )
                ORDER BY l.display_order
            ),
            '[]'::jsonb
        )
        INTO v_saved_links
        FROM public.announcement_link_tbl l
        WHERE l.announcement_id = p_announcement_id;

        IF v_saved_attachments IS DISTINCT FROM v_attachments
           OR v_saved_links IS DISTINCT FROM v_links THEN
            RAISE EXCEPTION
                'This request ID belongs to an announcement with different attachments or links';
        END IF;

        RETURN v_result || jsonb_build_object(
            'attachment_count', jsonb_array_length(v_attachments),
            'link_count', jsonb_array_length(v_links)
        );
    END IF;

    -- 5. For a new send, verify every object exists in private storage.
    FOR v_item IN
        SELECT value
        FROM jsonb_array_elements(v_attachments)
    LOOP
        v_path := v_item->>'storage_path';

        SELECT o.metadata
        INTO v_metadata
        FROM storage.objects o
        WHERE o.bucket_id = 'announcement-attachments'
          AND o.name = v_path
        FOR SHARE;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'Attachment upload is incomplete: %',
                v_item->>'file_name';
        END IF;

        IF v_metadata->>'size' IS NULL
           OR (v_metadata->>'size')::bigint
                IS DISTINCT FROM (v_item->>'file_size')::bigint
           OR lower(
                btrim(split_part(v_metadata->>'mimetype', ';', 1))
              ) IS DISTINCT FROM v_item->>'mime_type'
        THEN
            RAISE EXCEPTION
                'Uploaded attachment metadata does not match: %',
                v_item->>'file_name';
        END IF;
    END LOOP;

    -- 6. Save announcement and notifications using the existing function.
    v_result := public.send_system_announcement(
        p_announcement_id,
        p_subject,
        p_message,
        p_audience,
        p_recipient_ids
    );

    -- 7. Save attachment references in the same transaction.
    INSERT INTO public.announcement_attachment_tbl (
        announcement_id,
        file_name,
        storage_path,
        mime_type,
        file_size,
        display_order
    )
    SELECT
        p_announcement_id,
        item->>'file_name',
        item->>'storage_path',
        item->>'mime_type',
        (item->>'file_size')::bigint,
        position::integer
    FROM jsonb_array_elements(v_attachments)
        WITH ORDINALITY AS attachments(item, position);

    -- 8. Save links in the same transaction.
    INSERT INTO public.announcement_link_tbl (
        announcement_id,
        label,
        url,
        display_order
    )
    SELECT
        p_announcement_id,
        item->>'label',
        item->>'url',
        position::integer
    FROM jsonb_array_elements(v_links)
        WITH ORDINALITY AS links(item, position);

    RETURN v_result || jsonb_build_object(
        'attachment_count', jsonb_array_length(v_attachments),
        'link_count', jsonb_array_length(v_links)
    );
END;
$_$;


ALTER FUNCTION "public"."send_system_announcement_v2"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_attachments" "jsonb", "p_links" "jsonb") OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."performance_feedback_tbl" (
    "feedback_id" bigint NOT NULL,
    "result_id" bigint,
    "employee_id" "uuid" NOT NULL,
    "manager_id" "uuid",
    "feedback_text" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."performance_feedback_tbl" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_own_performance_feedback"("p_feedback_id" bigint, "p_original_text" "text", "p_new_text" "text") RETURNS SETOF "public"."performance_feedback_tbl"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
DECLARE
    v_feedback public.performance_feedback_tbl%ROWTYPE;
    v_count integer;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Please sign in again.';
    END IF;

    IF p_new_text IS NULL OR btrim(p_new_text) = '' THEN
        RAISE EXCEPTION 'Feedback cannot be empty.';
    END IF;

    SELECT f.*
    INTO v_feedback
    FROM public.performance_feedback_tbl f
    WHERE f.feedback_id = p_feedback_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Feedback was not found or your account cannot read it.';
    END IF;

    IF v_feedback.manager_id IS DISTINCT FROM auth.uid() THEN
        RAISE EXCEPTION
            'The signed-in account is not the author of this feedback.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.user_tbl m
        WHERE m.user_id = auth.uid()
          AND m.role_id = 2
    ) THEN
        RAISE EXCEPTION 'A manager account is required.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.user_tbl employee
        WHERE employee.user_id = v_feedback.employee_id
          AND employee.manager_id = auth.uid()
    ) THEN
        RAISE EXCEPTION
            'You are not the current manager of this employee.';
    END IF;

    IF v_feedback.feedback_text IS DISTINCT FROM p_original_text THEN
        RAISE EXCEPTION
            'Feedback has changed. Refresh the page and edit again.';
    END IF;

    RETURN QUERY
    UPDATE public.performance_feedback_tbl f
    SET feedback_text = p_new_text
    WHERE f.feedback_id = p_feedback_id
      AND f.manager_id = auth.uid()
      AND f.feedback_text IS NOT DISTINCT FROM p_original_text
    RETURNING f.*;

    GET DIAGNOSTICS v_count = ROW_COUNT;

    IF v_count <> 1 THEN
        RAISE EXCEPTION
            'Update was blocked by database permissions or a concurrent change. Check the UPDATE policy and refresh.';
    END IF;
END;
$$;


ALTER FUNCTION "public"."update_own_performance_feedback"("p_feedback_id" bigint, "p_original_text" "text", "p_new_text" "text") OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."aepm_deadline_state_tbl" (
    "task_id" "uuid" NOT NULL,
    "tracked_deadline" timestamp with time zone NOT NULL,
    "missed_count" integer DEFAULT 0 NOT NULL,
    "processed" boolean DEFAULT false NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "aepm_deadline_state_tbl_missed_count_check" CHECK ((("missed_count" >= 0) AND ("missed_count" <= 3)))
);


ALTER TABLE "public"."aepm_deadline_state_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."ai_config_tbl" (
    "ai_config_id" bigint NOT NULL,
    "model_name" character varying(100) DEFAULT 'gemini'::character varying,
    "recommendation_enabled" boolean DEFAULT true NOT NULL,
    "use_kpi" boolean DEFAULT true NOT NULL,
    "use_task_completion" boolean DEFAULT true NOT NULL,
    "use_attendance" boolean DEFAULT true NOT NULL,
    "use_missed_deadlines" boolean DEFAULT true NOT NULL,
    "use_performance_history" boolean DEFAULT true NOT NULL,
    "additional_prompt" "text",
    "updated_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "analysis_period_days" integer DEFAULT 90 NOT NULL,
    "minimum_data_points" integer DEFAULT 1 NOT NULL,
    "max_recommendations" integer DEFAULT 5 NOT NULL
);


ALTER TABLE "public"."ai_config_tbl" OWNER TO "postgres";


ALTER TABLE "public"."ai_config_tbl" ALTER COLUMN "ai_config_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."ai_config_tbl_ai_config_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."ai_performance_snapshot_tbl" (
    "snapshot_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "period_start" "date" NOT NULL,
    "period_end" "date" NOT NULL,
    "kpi_score" numeric(6,2),
    "task_completion_rate" numeric(6,2),
    "attendance_rate" numeric(6,2),
    "total_tasks" integer,
    "completed_tasks" integer,
    "missed_deadlines" integer,
    "escalation_count" integer,
    "additional_metrics" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "calculated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "ai_snapshot_period_valid" CHECK (("period_end" >= "period_start"))
);


ALTER TABLE "public"."ai_performance_snapshot_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."ai_recommendation_tbl" (
    "recommendation_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "requested_by" "uuid",
    "kpi_result_id" bigint,
    "performance_summary" "text",
    "strengths" "text",
    "areas_for_improvement" "text",
    "recommended_actions" "text",
    "suggested_training" "text",
    "suggested_interventions" "text",
    "model_name" character varying(100),
    "status" character varying(30) DEFAULT 'Generated'::character varying NOT NULL,
    "generated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "period_start" "date",
    "period_end" "date",
    "overall_assessment" "text",
    "explainable_recommendations" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "manager_interventions" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "performance_metrics" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "performance_evidence" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    CONSTRAINT "ai_recommendation_tbl_status_check" CHECK ((("status")::"text" = ANY ((ARRAY['Generated'::character varying, 'Viewed'::character varying, 'Archived'::character varying, 'Failed'::character varying])::"text"[])))
);


ALTER TABLE "public"."ai_recommendation_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."announcement_attachment_tbl" (
    "attachment_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "announcement_id" "uuid" NOT NULL,
    "file_name" "text" NOT NULL,
    "storage_path" "text" NOT NULL,
    "mime_type" "text" NOT NULL,
    "file_size" bigint NOT NULL,
    "display_order" integer NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "announcement_attachment_tbl_display_order_check" CHECK ((("display_order" >= 1) AND ("display_order" <= 5))),
    CONSTRAINT "announcement_attachment_tbl_file_name_check" CHECK ((("char_length"("btrim"("file_name")) >= 1) AND ("char_length"("btrim"("file_name")) <= 255))),
    CONSTRAINT "announcement_attachment_tbl_file_size_check" CHECK ((("file_size" >= 1) AND ("file_size" <= 10485760))),
    CONSTRAINT "announcement_attachment_tbl_mime_type_check" CHECK (("mime_type" = ANY (ARRAY['application/pdf'::"text", 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'::"text", 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'::"text", 'image/png'::"text", 'image/jpeg'::"text", 'text/plain'::"text"]))),
    CONSTRAINT "announcement_attachment_tbl_storage_path_check" CHECK (("char_length"("btrim"("storage_path")) > 0))
);


ALTER TABLE "public"."announcement_attachment_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."announcement_link_tbl" (
    "link_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "announcement_id" "uuid" NOT NULL,
    "label" "text" NOT NULL,
    "url" "text" NOT NULL,
    "display_order" integer NOT NULL,
    CONSTRAINT "announcement_link_tbl_display_order_check" CHECK ((("display_order" >= 1) AND ("display_order" <= 5))),
    CONSTRAINT "announcement_link_tbl_label_check" CHECK ((("char_length"("btrim"("label")) >= 1) AND ("char_length"("btrim"("label")) <= 150))),
    CONSTRAINT "announcement_link_tbl_url_check" CHECK (((("char_length"("url") >= 1) AND ("char_length"("url") <= 2048)) AND ("url" ~* '^https?://[^[:space:]]+$'::"text")))
);


ALTER TABLE "public"."announcement_link_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."anonymous_message_tbl" (
    "message_id" bigint NOT NULL,
    "report_id" "uuid" NOT NULL,
    "sender_type" character varying(30) NOT NULL,
    "sender_admin_id" "uuid",
    "message_text" "text" NOT NULL,
    "sent_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "is_read" boolean DEFAULT false NOT NULL,
    CONSTRAINT "aepm_sender_type_allowed" CHECK ((("sender_type")::"text" = ANY ((ARRAY['Anonymous Reporter'::character varying, 'Administrator'::character varying])::"text"[]))),
    CONSTRAINT "anonymous_message_tbl_sender_type_check" CHECK ((("sender_type")::"text" = ANY ((ARRAY['Anonymous Reporter'::character varying, 'Administrator'::character varying])::"text"[])))
);


ALTER TABLE "public"."anonymous_message_tbl" OWNER TO "postgres";


ALTER TABLE "public"."anonymous_message_tbl" ALTER COLUMN "message_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."anonymous_message_tbl_message_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."anonymous_report_tbl" (
    "report_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "report_category" character varying(100) NOT NULL,
    "report_description" "text" NOT NULL,
    "evidence_file" "text",
    "case_status" character varying(30) DEFAULT 'Submitted'::character varying NOT NULL,
    "submitted_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "reference_hash" "text" NOT NULL,
    "subject" character varying(200) NOT NULL,
    "resolution" "text",
    CONSTRAINT "aepm_case_status_allowed" CHECK ((("case_status")::"text" = ANY ((ARRAY['Submitted'::character varying, 'Under Review'::character varying, 'Under Investigation'::character varying, 'Resolved'::character varying, 'Closed'::character varying])::"text"[]))),
    CONSTRAINT "aepm_reference_hash_format" CHECK (("reference_hash" ~ '^[0-9a-f]{64}$'::"text")),
    CONSTRAINT "aepm_subject_nonblank" CHECK ((("subject")::"text" ~ '[^[:space:]]'::"text")),
    CONSTRAINT "anonymous_report_tbl_case_status_check" CHECK ((("case_status")::"text" = ANY ((ARRAY['Submitted'::character varying, 'Under Review'::character varying, 'Under Investigation'::character varying, 'Resolved'::character varying, 'Closed'::character varying])::"text"[])))
);


ALTER TABLE "public"."anonymous_report_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."attendance_qr_code_tbl" (
    "qr_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "qr_token" character varying(255) NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "expires_at" timestamp with time zone NOT NULL,
    "status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    CONSTRAINT "attendance_qr_code_tbl_status_check" CHECK ((("status")::"text" = ANY ((ARRAY['Active'::character varying, 'Expired'::character varying, 'Disabled'::character varying])::"text"[])))
);


ALTER TABLE "public"."attendance_qr_code_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."attendance_record_tbl" (
    "attendance_id" bigint NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "qr_id" "uuid",
    "attendance_date" "date" DEFAULT CURRENT_DATE NOT NULL,
    "check_in_time" timestamp with time zone,
    "check_out_time" timestamp with time zone,
    "attendance_status" character varying(30),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "overtime_minutes" integer DEFAULT 0 NOT NULL,
    CONSTRAINT "attendance_overtime_nonnegative" CHECK (("overtime_minutes" >= 0)),
    CONSTRAINT "attendance_record_tbl_attendance_status_check" CHECK ((("attendance_status" IS NULL) OR (("attendance_status")::"text" = ANY ((ARRAY['On Time'::character varying, 'Late'::character varying, 'Absent'::character varying, 'Half Day'::character varying])::"text"[]))))
);


ALTER TABLE "public"."attendance_record_tbl" OWNER TO "postgres";


ALTER TABLE "public"."attendance_record_tbl" ALTER COLUMN "attendance_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."attendance_record_tbl_attendance_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."chat_attachment_tbl" (
    "attachment_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "message_id" "uuid" NOT NULL,
    "file_name" "text" NOT NULL,
    "file_path" "text" NOT NULL,
    "file_type" "text",
    "file_size" bigint,
    "uploaded_by" "uuid" NOT NULL,
    "uploaded_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "chat_attachment_file_size_check" CHECK ((("file_size" IS NULL) OR (("file_size" > 0) AND ("file_size" <= 10485760))))
);


ALTER TABLE "public"."chat_attachment_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."chat_conversation_tbl" (
    "conversation_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "conversation_type" character varying(20) NOT NULL,
    "conversation_name" character varying(150),
    "private_key" "text",
    "created_by" "uuid" NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "chat_conversation_data_check" CHECK ((((("conversation_type")::"text" = 'PRIVATE'::"text") AND ("private_key" IS NOT NULL)) OR ((("conversation_type")::"text" = 'TEAM'::"text") AND ("private_key" IS NULL) AND ("conversation_name" IS NOT NULL) AND ("length"(TRIM(BOTH FROM "conversation_name")) > 0)))),
    CONSTRAINT "chat_conversation_type_check" CHECK ((("conversation_type")::"text" = ANY ((ARRAY['PRIVATE'::character varying, 'TEAM'::character varying])::"text"[])))
);


ALTER TABLE "public"."chat_conversation_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."chat_member_tbl" (
    "conversation_id" "uuid" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "member_role" character varying(20) DEFAULT 'MEMBER'::character varying NOT NULL,
    "joined_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "last_read_at" timestamp with time zone,
    "is_active" boolean DEFAULT true NOT NULL,
    CONSTRAINT "chat_member_role_check" CHECK ((("member_role")::"text" = ANY ((ARRAY['OWNER'::character varying, 'MEMBER'::character varying])::"text"[])))
);


ALTER TABLE "public"."chat_member_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."chat_message_tbl" (
    "message_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "conversation_id" "uuid" NOT NULL,
    "sender_id" "uuid" NOT NULL,
    "message_text" "text",
    "message_type" character varying(20) DEFAULT 'TEXT'::character varying NOT NULL,
    "reply_to_message_id" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "edited_at" timestamp with time zone,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "chat_message_content_check" CHECK (((("message_type")::"text" <> 'TEXT'::"text") OR (("message_text" IS NOT NULL) AND ("length"(TRIM(BOTH FROM "message_text")) > 0)))),
    CONSTRAINT "chat_message_type_check" CHECK ((("message_type")::"text" = ANY ((ARRAY['TEXT'::character varying, 'FILE'::character varying, 'SYSTEM'::character varying])::"text"[])))
);


ALTER TABLE "public"."chat_message_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."deadline_config" (
    "config_id" integer DEFAULT 1 NOT NULL,
    "default_duration_days" integer DEFAULT 7 NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_by" "uuid",
    CONSTRAINT "deadline_config_config_id_check" CHECK (("config_id" = 1)),
    CONSTRAINT "deadline_config_default_duration_days_check" CHECK (("default_duration_days" > 0))
);


ALTER TABLE "public"."deadline_config" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."employee_daily_task_tbl" (
    "daily_task_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "task_title" character varying(150) NOT NULL,
    "task_description" "text",
    "category" character varying(50) DEFAULT 'Other'::character varying NOT NULL,
    "priority" character varying(20) DEFAULT 'Medium'::character varying NOT NULL,
    "task_date" "date" DEFAULT CURRENT_DATE NOT NULL,
    "due_time" time without time zone,
    "task_status" character varying(20) DEFAULT 'Pending'::character varying NOT NULL,
    "completed_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "employee_daily_task_category_check" CHECK ((("category")::"text" = ANY ((ARRAY['Email'::character varying, 'Report'::character varying, 'Meeting'::character varying, 'Follow-up'::character varying, 'Documentation'::character varying, 'Development'::character varying, 'Other'::character varying])::"text"[]))),
    CONSTRAINT "employee_daily_task_priority_check" CHECK ((("priority")::"text" = ANY ((ARRAY['Low'::character varying, 'Medium'::character varying, 'High'::character varying])::"text"[]))),
    CONSTRAINT "employee_daily_task_status_check" CHECK ((("task_status")::"text" = ANY ((ARRAY['Pending'::character varying, 'In Progress'::character varying, 'Completed'::character varying, 'Cancelled'::character varying])::"text"[]))),
    CONSTRAINT "employee_daily_task_title_check" CHECK (("length"("btrim"(("task_title")::"text")) > 0))
);


ALTER TABLE "public"."employee_daily_task_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."escalation_rule_tbl" (
    "rule_id" bigint NOT NULL,
    "rule_name" character varying(100) NOT NULL,
    "escalation_level" integer NOT NULL,
    "missed_deadline_count" integer NOT NULL,
    "action_type" character varying(50) NOT NULL,
    "extension_days" integer DEFAULT 0,
    "description" "text",
    "status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "escalation_rule_tbl_action_type_check" CHECK ((("action_type")::"text" = ANY ((ARRAY['Reminder'::character varying, 'Deadline Extension'::character varying, 'Reduce Complexity'::character varying, 'Create Subtasks'::character varying, 'Performance Alert'::character varying, 'Manager Intervention'::character varying])::"text"[]))),
    CONSTRAINT "escalation_rule_tbl_escalation_level_check" CHECK (("escalation_level" >= 1)),
    CONSTRAINT "escalation_rule_tbl_extension_days_check" CHECK (("extension_days" >= 0)),
    CONSTRAINT "escalation_rule_tbl_missed_deadline_count_check" CHECK (("missed_deadline_count" >= 1)),
    CONSTRAINT "escalation_rule_tbl_status_check" CHECK ((("status")::"text" = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::"text"[])))
);


ALTER TABLE "public"."escalation_rule_tbl" OWNER TO "postgres";


ALTER TABLE "public"."escalation_rule_tbl" ALTER COLUMN "rule_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."escalation_rule_tbl_rule_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."extension_request_tbl" (
    "request_id" bigint NOT NULL,
    "task_id" "uuid" NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "requested_days" integer NOT NULL,
    "original_deadline" timestamp with time zone NOT NULL,
    "proposed_deadline" timestamp with time zone NOT NULL,
    "reason_category" character varying(100),
    "justification" "text",
    "status" character varying(30) DEFAULT 'Pending'::character varying NOT NULL,
    "reviewed_by" "uuid",
    "manager_feedback" "text",
    "submitted_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "reviewed_at" timestamp with time zone,
    CONSTRAINT "extension_request_tbl_requested_days_check" CHECK (("requested_days" > 0)),
    CONSTRAINT "extension_request_tbl_status_check" CHECK ((("status")::"text" = ANY ((ARRAY['Pending'::character varying, 'Approved'::character varying, 'Rejected'::character varying, 'Cancelled'::character varying])::"text"[])))
);


ALTER TABLE "public"."extension_request_tbl" OWNER TO "postgres";


ALTER TABLE "public"."extension_request_tbl" ALTER COLUMN "request_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."extension_request_tbl_request_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."holiday_tbl" (
    "holiday_id" bigint NOT NULL,
    "holiday_name" character varying(150) NOT NULL,
    "holiday_date" "date",
    "description" "text",
    "is_non_working_day" boolean DEFAULT true NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "start_date" "date" NOT NULL,
    "end_date" "date" NOT NULL,
    CONSTRAINT "holiday_valid_date_range" CHECK (("end_date" >= "start_date"))
);


ALTER TABLE "public"."holiday_tbl" OWNER TO "postgres";


ALTER TABLE "public"."holiday_tbl" ALTER COLUMN "holiday_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."holiday_tbl_holiday_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."investigation_tbl" (
    "investigation_id" bigint NOT NULL,
    "report_id" "uuid" NOT NULL,
    "administrator_id" "uuid",
    "investigation_note" "text",
    "previous_status" character varying(30),
    "new_status" character varying(30),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "resolution" "text",
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "aepm_new_status_allowed" CHECK ((("new_status" IS NULL) OR (("new_status")::"text" = ANY ((ARRAY['Submitted'::character varying, 'Under Review'::character varying, 'Under Investigation'::character varying, 'Resolved'::character varying, 'Closed'::character varying])::"text"[])))),
    CONSTRAINT "aepm_previous_status_allowed" CHECK ((("previous_status" IS NULL) OR (("previous_status")::"text" = ANY ((ARRAY['Submitted'::character varying, 'Under Review'::character varying, 'Under Investigation'::character varying, 'Resolved'::character varying, 'Closed'::character varying])::"text"[])))),
    CONSTRAINT "investigation_tbl_new_status_check" CHECK ((("new_status" IS NULL) OR (("new_status")::"text" = ANY ((ARRAY['Submitted'::character varying, 'Under Review'::character varying, 'Under Investigation'::character varying, 'Resolved'::character varying, 'Closed'::character varying])::"text"[])))),
    CONSTRAINT "investigation_tbl_previous_status_check" CHECK ((("previous_status" IS NULL) OR (("previous_status")::"text" = ANY ((ARRAY['Submitted'::character varying, 'Under Review'::character varying, 'Under Investigation'::character varying, 'Resolved'::character varying, 'Closed'::character varying])::"text"[]))))
);


ALTER TABLE "public"."investigation_tbl" OWNER TO "postgres";


ALTER TABLE "public"."investigation_tbl" ALTER COLUMN "investigation_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."investigation_tbl_investigation_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."kpi_component_tbl" (
    "component_id" bigint NOT NULL,
    "config_id" bigint NOT NULL,
    "component_name" character varying(100) NOT NULL,
    "weighting" numeric(5,2) NOT NULL,
    "component_status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    CONSTRAINT "kpi_component_tbl_component_status_check" CHECK ((("component_status")::"text" = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::"text"[]))),
    CONSTRAINT "kpi_component_tbl_weighting_check" CHECK ((("weighting" >= (0)::numeric) AND ("weighting" <= (100)::numeric)))
);


ALTER TABLE "public"."kpi_component_tbl" OWNER TO "postgres";


ALTER TABLE "public"."kpi_component_tbl" ALTER COLUMN "component_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."kpi_component_tbl_component_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."kpi_config_tbl" (
    "config_id" bigint NOT NULL,
    "config_name" character varying(100) NOT NULL,
    "risk_threshold" numeric(5,2) DEFAULT 50 NOT NULL,
    "effective_date" "date" DEFAULT CURRENT_DATE NOT NULL,
    "config_status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "kpi_config_tbl_config_status_check" CHECK ((("config_status")::"text" = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::"text"[]))),
    CONSTRAINT "kpi_config_tbl_risk_threshold_check" CHECK ((("risk_threshold" >= (0)::numeric) AND ("risk_threshold" <= (100)::numeric)))
);


ALTER TABLE "public"."kpi_config_tbl" OWNER TO "postgres";


ALTER TABLE "public"."kpi_config_tbl" ALTER COLUMN "config_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."kpi_config_tbl_config_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."kpi_result_tbl" (
    "result_id" bigint NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "config_id" bigint,
    "evaluation_start_date" "date" NOT NULL,
    "evaluation_end_date" "date" NOT NULL,
    "productivity_score" numeric(5,2) DEFAULT 0,
    "timeliness_score" numeric(5,2) DEFAULT 0,
    "completion_rate" numeric(5,2) DEFAULT 0,
    "attendance_score" numeric(5,2) DEFAULT 0,
    "overall_kpi_score" numeric(5,2) DEFAULT 0,
    "performance_status" character varying(30),
    "calculated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "kpi_result_tbl_attendance_score_check" CHECK ((("attendance_score" >= (0)::numeric) AND ("attendance_score" <= (100)::numeric))),
    CONSTRAINT "kpi_result_tbl_completion_rate_check" CHECK ((("completion_rate" >= (0)::numeric) AND ("completion_rate" <= (100)::numeric))),
    CONSTRAINT "kpi_result_tbl_overall_kpi_score_check" CHECK ((("overall_kpi_score" >= (0)::numeric) AND ("overall_kpi_score" <= (100)::numeric))),
    CONSTRAINT "kpi_result_tbl_productivity_score_check" CHECK ((("productivity_score" >= (0)::numeric) AND ("productivity_score" <= (100)::numeric))),
    CONSTRAINT "kpi_result_tbl_timeliness_score_check" CHECK ((("timeliness_score" >= (0)::numeric) AND ("timeliness_score" <= (100)::numeric))),
    CONSTRAINT "valid_evaluation_period" CHECK (("evaluation_end_date" >= "evaluation_start_date"))
);


ALTER TABLE "public"."kpi_result_tbl" OWNER TO "postgres";


ALTER TABLE "public"."kpi_result_tbl" ALTER COLUMN "result_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."kpi_result_tbl_result_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."notification_rule_tbl" (
    "notification_rule_id" bigint NOT NULL,
    "rule_name" character varying(100) NOT NULL,
    "event_type" character varying(100) NOT NULL,
    "template_id" bigint,
    "send_before_hours" integer DEFAULT 0,
    "recipient_role" character varying(30),
    "status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "notification_rule_tbl_send_before_hours_check" CHECK (("send_before_hours" >= 0)),
    CONSTRAINT "notification_rule_tbl_status_check" CHECK ((("status")::"text" = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::"text"[])))
);


ALTER TABLE "public"."notification_rule_tbl" OWNER TO "postgres";


ALTER TABLE "public"."notification_rule_tbl" ALTER COLUMN "notification_rule_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."notification_rule_tbl_notification_rule_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."notification_tbl" (
    "notification_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "recipient_id" "uuid" NOT NULL,
    "title" character varying(150) NOT NULL,
    "message" "text" NOT NULL,
    "notification_type" character varying(50) NOT NULL,
    "related_task_id" "uuid",
    "related_escalation_id" bigint,
    "is_read" boolean DEFAULT false NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "read_at" timestamp with time zone,
    "event_key" "text",
    "related_progress_submission_id" "uuid"
);


ALTER TABLE "public"."notification_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."notification_template_tbl" (
    "template_id" bigint NOT NULL,
    "template_name" character varying(100) NOT NULL,
    "notification_type" character varying(50) NOT NULL,
    "title_template" character varying(150) NOT NULL,
    "message_template" "text" NOT NULL,
    "status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "notification_template_tbl_status_check" CHECK ((("status")::"text" = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::"text"[])))
);


ALTER TABLE "public"."notification_template_tbl" OWNER TO "postgres";


ALTER TABLE "public"."notification_template_tbl" ALTER COLUMN "template_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."notification_template_tbl_template_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



ALTER TABLE "public"."performance_feedback_tbl" ALTER COLUMN "feedback_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."performance_feedback_tbl_feedback_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."performance_report_tbl" (
    "report_id" bigint NOT NULL,
    "report_type" character varying(50) NOT NULL,
    "generated_by" "uuid",
    "employee_id" "uuid",
    "department" character varying(100),
    "report_start_date" "date",
    "report_end_date" "date",
    "report_file" "text",
    "file_format" character varying(20),
    "generated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."performance_report_tbl" OWNER TO "postgres";


ALTER TABLE "public"."performance_report_tbl" ALTER COLUMN "report_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."performance_report_tbl_report_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."task_escalation_tbl" (
    "escalation_id" bigint NOT NULL,
    "task_id" "uuid" NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "rule_id" bigint,
    "current_level" integer DEFAULT 1 NOT NULL,
    "missed_deadline_count" integer DEFAULT 1 NOT NULL,
    "reason" "text",
    "previous_deadline" timestamp with time zone,
    "new_deadline" timestamp with time zone,
    "status" character varying(30) DEFAULT 'Active'::character varying NOT NULL,
    "triggered_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "resolved_at" timestamp with time zone,
    "manager_decision" character varying(20),
    "decided_by" "uuid",
    "decided_at" timestamp with time zone,
    "acknowledged_by" "uuid",
    "acknowledged_at" timestamp with time zone,
    "follow_up_note" "text",
    "note_updated_at" timestamp with time zone,
    CONSTRAINT "task_escalation_tbl_current_level_check" CHECK (("current_level" >= 1)),
    CONSTRAINT "task_escalation_tbl_missed_deadline_count_check" CHECK (("missed_deadline_count" >= 1)),
    CONSTRAINT "task_escalation_tbl_status_check" CHECK ((("status")::"text" = ANY ((ARRAY['Active'::character varying, 'Resolved'::character varying, 'Cancelled'::character varying])::"text"[])))
);


ALTER TABLE "public"."task_escalation_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."task_tbl" (
    "task_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "task_title" character varying(150) NOT NULL,
    "task_description" "text",
    "category_id" bigint,
    "assigned_employee_id" "uuid",
    "assigned_by" "uuid",
    "priority" character varying(20) DEFAULT 'Medium'::character varying NOT NULL,
    "difficulty_level" character varying(30) DEFAULT 'Medium'::character varying NOT NULL,
    "task_status" character varying(30) DEFAULT 'Pending'::character varying NOT NULL,
    "progress" numeric(5,2) DEFAULT 0 NOT NULL,
    "assigned_date" timestamp with time zone DEFAULT "now"(),
    "due_date" timestamp with time zone,
    "acceptance_date" timestamp with time zone,
    "completion_date" timestamp with time zone,
    "completion_criteria" "text",
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "assignment_type" character varying(20) DEFAULT 'INDIVIDUAL'::character varying,
    CONSTRAINT "task_tbl_assignment_type_check" CHECK ((("assignment_type")::"text" = ANY ((ARRAY['INDIVIDUAL'::character varying, 'TEAM'::character varying])::"text"[]))),
    CONSTRAINT "task_tbl_difficulty_level_check" CHECK ((("difficulty_level")::"text" = ANY ((ARRAY['Easy'::character varying, 'Medium'::character varying, 'Hard'::character varying, 'Advanced'::character varying])::"text"[]))),
    CONSTRAINT "task_tbl_priority_check" CHECK ((("priority")::"text" = ANY ((ARRAY['Low'::character varying, 'Medium'::character varying, 'High'::character varying, 'Urgent'::character varying])::"text"[]))),
    CONSTRAINT "task_tbl_progress_check" CHECK ((("progress" >= (0)::numeric) AND ("progress" <= (100)::numeric))),
    CONSTRAINT "task_tbl_task_status_check" CHECK ((("task_status")::"text" = ANY ((ARRAY['Locked'::character varying, 'Pending'::character varying, 'Accepted'::character varying, 'In Progress'::character varying, 'Completed'::character varying, 'Overdue'::character varying, 'Cancelled'::character varying])::"text"[])))
);


ALTER TABLE "public"."task_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."user_tbl" (
    "user_id" "uuid" NOT NULL,
    "full_name" character varying(100) NOT NULL,
    "username" character varying(50),
    "email" character varying(100) NOT NULL,
    "contact_number" character varying(20),
    "department" character varying(100),
    "role_id" bigint,
    "manager_id" "uuid",
    "account_status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    "profile_image" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "employee_id" character varying(50),
    CONSTRAINT "user_tbl_account_status_check" CHECK ((("account_status")::"text" = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::"text"[])))
);


ALTER TABLE "public"."user_tbl" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."performance_risk_history_v" WITH ("security_invoker"='true') AS
 SELECT "e"."escalation_id" AS "risk_id",
    "e"."task_id",
    "t"."task_title",
    "e"."employee_id",
    "u"."employee_id" AS "employee_code",
    "u"."full_name" AS "employee_name",
    "u"."department",
    "e"."current_level" AS "escalation_level",
    "e"."status" AS "risk_status",
    "e"."manager_decision",
    "e"."follow_up_note",
    "e"."previous_deadline",
    "e"."decided_at",
    "e"."resolved_at",
    "t"."task_status",
    "t"."completion_date"
   FROM (("public"."task_escalation_tbl" "e"
     JOIN "public"."task_tbl" "t" ON (("t"."task_id" = "e"."task_id")))
     JOIN "public"."user_tbl" "u" ON (("u"."user_id" = "e"."employee_id")))
  WHERE ("e"."current_level" = 3);


ALTER VIEW "public"."performance_risk_history_v" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."role_tbl" (
    "role_id" bigint NOT NULL,
    "role_name" character varying(30) NOT NULL,
    "role_description" character varying(255)
);


ALTER TABLE "public"."role_tbl" OWNER TO "postgres";


ALTER TABLE "public"."role_tbl" ALTER COLUMN "role_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."role_tbl_role_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."scheduled_announcement_tbl" (
    "schedule_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "created_by" "uuid" NOT NULL,
    "template_id" bigint,
    "subject" character varying(150) NOT NULL,
    "message" "text" NOT NULL,
    "audience" "text" NOT NULL,
    "requested_recipient_ids" "uuid"[] DEFAULT '{}'::"uuid"[] NOT NULL,
    "attachments" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "links" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "scheduled_at" timestamp with time zone NOT NULL,
    "status" "text" DEFAULT 'Pending'::"text" NOT NULL,
    "sent_at" timestamp with time zone,
    "last_error" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "scheduled_announcement_recipients_check" CHECK ((("array_position"("requested_recipient_ids", NULL::"uuid") IS NULL) AND ((("audience" = 'Selected'::"text") AND ("cardinality"("requested_recipient_ids") > 0)) OR (("audience" <> 'Selected'::"text") AND ("cardinality"("requested_recipient_ids") = 0))))),
    CONSTRAINT "scheduled_announcement_sent_state_check" CHECK (((("status" = 'Sent'::"text") AND ("sent_at" IS NOT NULL)) OR (("status" <> 'Sent'::"text") AND ("sent_at" IS NULL)))),
    CONSTRAINT "scheduled_announcement_tbl_attachments_check" CHECK ((("jsonb_typeof"("attachments") = 'array'::"text") AND ("jsonb_array_length"("attachments") <= 5))),
    CONSTRAINT "scheduled_announcement_tbl_audience_check" CHECK (("audience" = ANY (ARRAY['Managers'::"text", 'Employees'::"text", 'Both'::"text", 'Selected'::"text"]))),
    CONSTRAINT "scheduled_announcement_tbl_links_check" CHECK ((("jsonb_typeof"("links") = 'array'::"text") AND ("jsonb_array_length"("links") <= 5))),
    CONSTRAINT "scheduled_announcement_tbl_message_check" CHECK ((("char_length"("btrim"("message")) >= 1) AND ("char_length"("btrim"("message")) <= 10000))),
    CONSTRAINT "scheduled_announcement_tbl_status_check" CHECK (("status" = ANY (ARRAY['Pending'::"text", 'Paused'::"text", 'Sent'::"text", 'Cancelled'::"text", 'Failed'::"text"]))),
    CONSTRAINT "scheduled_announcement_tbl_subject_check" CHECK ((("char_length"("btrim"(("subject")::"text")) >= 1) AND ("char_length"("btrim"(("subject")::"text")) <= 150)))
);


ALTER TABLE "public"."scheduled_announcement_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."system_announcement_tbl" (
    "announcement_id" "uuid" NOT NULL,
    "sender_id" "uuid" NOT NULL,
    "subject" character varying(150) NOT NULL,
    "message" "text" NOT NULL,
    "audience" "text" NOT NULL,
    "requested_recipient_ids" "uuid"[] DEFAULT '{}'::"uuid"[] NOT NULL,
    "recipient_ids" "uuid"[] NOT NULL,
    "recipient_count" integer NOT NULL,
    "sent_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "system_announcement_tbl_audience_check" CHECK (("audience" = ANY (ARRAY['Managers'::"text", 'Employees'::"text", 'Both'::"text", 'Selected'::"text"]))),
    CONSTRAINT "system_announcement_tbl_check" CHECK (("recipient_count" = "cardinality"("recipient_ids"))),
    CONSTRAINT "system_announcement_tbl_message_check" CHECK ((("char_length"("btrim"("message")) >= 1) AND ("char_length"("btrim"("message")) <= 10000))),
    CONSTRAINT "system_announcement_tbl_recipient_count_check" CHECK (("recipient_count" > 0)),
    CONSTRAINT "system_announcement_tbl_subject_check" CHECK ((("char_length"("btrim"(("subject")::"text")) >= 1) AND ("char_length"("btrim"(("subject")::"text")) <= 150)))
);


ALTER TABLE "public"."system_announcement_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."system_config_tbl" (
    "config_id" bigint NOT NULL,
    "config_key" character varying(100) NOT NULL,
    "config_value" "text",
    "config_type" character varying(30) DEFAULT 'string'::character varying,
    "description" "text",
    "is_active" boolean DEFAULT true NOT NULL,
    "updated_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."system_config_tbl" OWNER TO "postgres";


ALTER TABLE "public"."system_config_tbl" ALTER COLUMN "config_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."system_config_tbl_config_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."task_assignment_tbl" (
    "assignment_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "task_id" "uuid" NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "assigned_by" "uuid",
    "assignment_status" character varying(30) DEFAULT 'Pending'::character varying NOT NULL,
    "individual_progress" integer DEFAULT 0 NOT NULL,
    "accepted_at" timestamp with time zone,
    "completed_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "due_date" timestamp with time zone,
    CONSTRAINT "task_assignment_progress_check" CHECK ((("individual_progress" >= 0) AND ("individual_progress" <= 100))),
    CONSTRAINT "task_assignment_status_check" CHECK ((("assignment_status")::"text" = ANY ((ARRAY['Pending'::character varying, 'Accepted'::character varying, 'In Progress'::character varying, 'Completed'::character varying, 'Rejected'::character varying])::"text"[])))
);


ALTER TABLE "public"."task_assignment_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."task_attachment_tbl" (
    "attachment_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "task_id" "uuid" NOT NULL,
    "file_name" "text" NOT NULL,
    "storage_path" "text" NOT NULL,
    "mime_type" "text",
    "file_size" bigint NOT NULL,
    "uploaded_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "task_attachment_file_size_check" CHECK ((("file_size" > 0) AND ("file_size" <= 10485760)))
);


ALTER TABLE "public"."task_attachment_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."task_category_tbl" (
    "category_id" bigint NOT NULL,
    "category_name" character varying(100) NOT NULL,
    "description" "text",
    "category_status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "task_category_tbl_category_status_check" CHECK ((("category_status")::"text" = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::"text"[])))
);


ALTER TABLE "public"."task_category_tbl" OWNER TO "postgres";


ALTER TABLE "public"."task_category_tbl" ALTER COLUMN "category_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."task_category_tbl_category_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."task_chat_message_tbl" (
    "message_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "task_id" "uuid" NOT NULL,
    "sender_id" "uuid" NOT NULL,
    "message_text" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "edited_at" timestamp with time zone,
    "is_deleted" boolean DEFAULT false NOT NULL,
    CONSTRAINT "task_chat_message_not_blank" CHECK (("length"(TRIM(BOTH FROM "message_text")) > 0))
);


ALTER TABLE "public"."task_chat_message_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."task_dependency_tbl" (
    "dependency_id" bigint NOT NULL,
    "prerequisite_task_id" "uuid" NOT NULL,
    "next_task_id" "uuid" NOT NULL,
    "rule_status" character varying(20) DEFAULT 'Active'::character varying NOT NULL,
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "chk_dependency_different_tasks" CHECK (("prerequisite_task_id" <> "next_task_id")),
    CONSTRAINT "different_dependency_tasks" CHECK (("prerequisite_task_id" <> "next_task_id")),
    CONSTRAINT "task_dependency_tbl_rule_status_check" CHECK ((("rule_status")::"text" = ANY ((ARRAY['Active'::character varying, 'Inactive'::character varying])::"text"[])))
);


ALTER TABLE "public"."task_dependency_tbl" OWNER TO "postgres";


ALTER TABLE "public"."task_dependency_tbl" ALTER COLUMN "dependency_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."task_dependency_tbl_dependency_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



ALTER TABLE "public"."task_escalation_tbl" ALTER COLUMN "escalation_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."task_escalation_tbl_escalation_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."task_progress_evidence_tbl" (
    "evidence_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "submission_id" "uuid" NOT NULL,
    "file_name" "text" NOT NULL,
    "file_path" "text" NOT NULL,
    "file_type" "text",
    "file_size" bigint,
    "uploaded_by" "uuid" NOT NULL,
    "uploaded_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."task_progress_evidence_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."task_progress_submission_tbl" (
    "submission_id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "task_id" "uuid" NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "proposed_progress" numeric(5,2) NOT NULL,
    "progress_note" "text" NOT NULL,
    "status" character varying(30) DEFAULT 'Pending'::character varying NOT NULL,
    "verification_deadline" timestamp with time zone DEFAULT ("now"() + '24:00:00'::interval) NOT NULL,
    "verification_method" character varying(20),
    "system_confidence" numeric(5,2),
    "system_reason" "text",
    "reviewed_by" "uuid",
    "review_comment" "text",
    "submitted_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "reviewed_at" timestamp with time zone,
    CONSTRAINT "task_progress_submission_tbl_proposed_progress_check" CHECK ((("proposed_progress" >= (0)::numeric) AND ("proposed_progress" <= (100)::numeric))),
    CONSTRAINT "task_progress_submission_tbl_status_check" CHECK ((("status")::"text" = ANY ((ARRAY['Pending'::character varying, 'Pending Manager Review'::character varying, 'Approved'::character varying, 'Rejected'::character varying, 'Revision Required'::character varying, 'System Approved'::character varying, 'Needs Manager Review'::character varying])::"text"[]))),
    CONSTRAINT "task_progress_submission_tbl_system_confidence_check" CHECK ((("system_confidence" >= (0)::numeric) AND ("system_confidence" <= (100)::numeric))),
    CONSTRAINT "task_progress_submission_tbl_verification_method_check" CHECK ((("verification_method")::"text" = ANY ((ARRAY['MANAGER'::character varying, 'SYSTEM'::character varying])::"text"[])))
);


ALTER TABLE "public"."task_progress_submission_tbl" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."task_progress_tbl" (
    "progress_id" bigint NOT NULL,
    "task_id" "uuid" NOT NULL,
    "employee_id" "uuid" NOT NULL,
    "progress_percentage" numeric(5,2) NOT NULL,
    "progress_note" "text",
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "task_progress_tbl_progress_percentage_check" CHECK ((("progress_percentage" >= (0)::numeric) AND ("progress_percentage" <= (100)::numeric)))
);


ALTER TABLE "public"."task_progress_tbl" OWNER TO "postgres";


ALTER TABLE "public"."task_progress_tbl" ALTER COLUMN "progress_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."task_progress_tbl_progress_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."task_progress_verification_config_tbl" (
    "config_id" bigint NOT NULL,
    "review_timeout_hours" integer DEFAULT 24 NOT NULL,
    "auto_approval_enabled" boolean DEFAULT true NOT NULL,
    "minimum_confidence" numeric(5,2) DEFAULT 80 NOT NULL,
    "max_auto_progress_increase" numeric(5,2) DEFAULT 20 NOT NULL,
    "allow_auto_approve_completion" boolean DEFAULT false NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."task_progress_verification_config_tbl" OWNER TO "postgres";


ALTER TABLE "public"."task_progress_verification_config_tbl" ALTER COLUMN "config_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."task_progress_verification_config_tbl_config_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."working_hours_tbl" (
    "working_hours_id" bigint NOT NULL,
    "day_of_week" character varying(10) NOT NULL,
    "start_time" time without time zone,
    "end_time" time without time zone,
    "break_start_time" time without time zone,
    "break_end_time" time without time zone,
    "grace_period_minutes" integer DEFAULT 0 NOT NULL,
    "is_working_day" boolean DEFAULT true NOT NULL,
    "updated_by" "uuid",
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "working_hours_tbl_day_of_week_check" CHECK ((("day_of_week")::"text" = ANY ((ARRAY['Monday'::character varying, 'Tuesday'::character varying, 'Wednesday'::character varying, 'Thursday'::character varying, 'Friday'::character varying, 'Saturday'::character varying, 'Sunday'::character varying])::"text"[]))),
    CONSTRAINT "working_hours_tbl_grace_period_minutes_check" CHECK (("grace_period_minutes" >= 0))
);


ALTER TABLE "public"."working_hours_tbl" OWNER TO "postgres";


ALTER TABLE "public"."working_hours_tbl" ALTER COLUMN "working_hours_id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."working_hours_tbl_working_hours_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



ALTER TABLE ONLY "public"."aepm_deadline_state_tbl"
    ADD CONSTRAINT "aepm_deadline_state_tbl_pkey" PRIMARY KEY ("task_id");



ALTER TABLE ONLY "public"."ai_config_tbl"
    ADD CONSTRAINT "ai_config_tbl_pkey" PRIMARY KEY ("ai_config_id");



ALTER TABLE ONLY "public"."ai_performance_snapshot_tbl"
    ADD CONSTRAINT "ai_performance_snapshot_tbl_pkey" PRIMARY KEY ("snapshot_id");



ALTER TABLE ONLY "public"."ai_recommendation_tbl"
    ADD CONSTRAINT "ai_recommendation_tbl_pkey" PRIMARY KEY ("recommendation_id");



ALTER TABLE ONLY "public"."ai_performance_snapshot_tbl"
    ADD CONSTRAINT "ai_snapshot_unique" UNIQUE ("employee_id", "period_start", "period_end");



ALTER TABLE ONLY "public"."announcement_attachment_tbl"
    ADD CONSTRAINT "announcement_attachment_tbl_announcement_id_display_order_key" UNIQUE ("announcement_id", "display_order");



ALTER TABLE ONLY "public"."announcement_attachment_tbl"
    ADD CONSTRAINT "announcement_attachment_tbl_pkey" PRIMARY KEY ("attachment_id");



ALTER TABLE ONLY "public"."announcement_attachment_tbl"
    ADD CONSTRAINT "announcement_attachment_tbl_storage_path_key" UNIQUE ("storage_path");



ALTER TABLE ONLY "public"."announcement_link_tbl"
    ADD CONSTRAINT "announcement_link_tbl_announcement_id_display_order_key" UNIQUE ("announcement_id", "display_order");



ALTER TABLE ONLY "public"."announcement_link_tbl"
    ADD CONSTRAINT "announcement_link_tbl_pkey" PRIMARY KEY ("link_id");



ALTER TABLE ONLY "public"."anonymous_message_tbl"
    ADD CONSTRAINT "anonymous_message_tbl_pkey" PRIMARY KEY ("message_id");



ALTER TABLE ONLY "public"."anonymous_report_tbl"
    ADD CONSTRAINT "anonymous_report_tbl_pkey" PRIMARY KEY ("report_id");



ALTER TABLE ONLY "public"."attendance_qr_code_tbl"
    ADD CONSTRAINT "attendance_qr_code_tbl_pkey" PRIMARY KEY ("qr_id");



ALTER TABLE ONLY "public"."attendance_qr_code_tbl"
    ADD CONSTRAINT "attendance_qr_code_tbl_qr_token_key" UNIQUE ("qr_token");



ALTER TABLE ONLY "public"."attendance_record_tbl"
    ADD CONSTRAINT "attendance_record_tbl_pkey" PRIMARY KEY ("attendance_id");



ALTER TABLE ONLY "public"."chat_attachment_tbl"
    ADD CONSTRAINT "chat_attachment_tbl_pkey" PRIMARY KEY ("attachment_id");



ALTER TABLE ONLY "public"."chat_conversation_tbl"
    ADD CONSTRAINT "chat_conversation_tbl_pkey" PRIMARY KEY ("conversation_id");



ALTER TABLE ONLY "public"."chat_conversation_tbl"
    ADD CONSTRAINT "chat_conversation_tbl_private_key_key" UNIQUE ("private_key");



ALTER TABLE ONLY "public"."chat_member_tbl"
    ADD CONSTRAINT "chat_member_tbl_pkey" PRIMARY KEY ("conversation_id", "user_id");



ALTER TABLE ONLY "public"."chat_message_tbl"
    ADD CONSTRAINT "chat_message_tbl_pkey" PRIMARY KEY ("message_id");



ALTER TABLE ONLY "public"."deadline_config"
    ADD CONSTRAINT "deadline_config_pkey" PRIMARY KEY ("config_id");



ALTER TABLE ONLY "public"."employee_daily_task_tbl"
    ADD CONSTRAINT "employee_daily_task_tbl_pkey" PRIMARY KEY ("daily_task_id");



ALTER TABLE ONLY "public"."escalation_rule_tbl"
    ADD CONSTRAINT "escalation_rule_tbl_pkey" PRIMARY KEY ("rule_id");



ALTER TABLE ONLY "public"."extension_request_tbl"
    ADD CONSTRAINT "extension_request_tbl_pkey" PRIMARY KEY ("request_id");



ALTER TABLE ONLY "public"."holiday_tbl"
    ADD CONSTRAINT "holiday_tbl_pkey" PRIMARY KEY ("holiday_id");



ALTER TABLE ONLY "public"."investigation_tbl"
    ADD CONSTRAINT "investigation_tbl_pkey" PRIMARY KEY ("investigation_id");



ALTER TABLE ONLY "public"."kpi_component_tbl"
    ADD CONSTRAINT "kpi_component_tbl_pkey" PRIMARY KEY ("component_id");



ALTER TABLE ONLY "public"."kpi_config_tbl"
    ADD CONSTRAINT "kpi_config_tbl_pkey" PRIMARY KEY ("config_id");



ALTER TABLE ONLY "public"."kpi_result_tbl"
    ADD CONSTRAINT "kpi_result_tbl_pkey" PRIMARY KEY ("result_id");



ALTER TABLE ONLY "public"."notification_rule_tbl"
    ADD CONSTRAINT "notification_rule_tbl_pkey" PRIMARY KEY ("notification_rule_id");



ALTER TABLE ONLY "public"."notification_tbl"
    ADD CONSTRAINT "notification_tbl_pkey" PRIMARY KEY ("notification_id");



ALTER TABLE ONLY "public"."notification_template_tbl"
    ADD CONSTRAINT "notification_template_tbl_pkey" PRIMARY KEY ("template_id");



ALTER TABLE ONLY "public"."notification_template_tbl"
    ADD CONSTRAINT "notification_template_tbl_template_name_key" UNIQUE ("template_name");



ALTER TABLE ONLY "public"."attendance_record_tbl"
    ADD CONSTRAINT "one_attendance_record_per_day" UNIQUE ("employee_id", "attendance_date");



ALTER TABLE ONLY "public"."performance_feedback_tbl"
    ADD CONSTRAINT "performance_feedback_tbl_pkey" PRIMARY KEY ("feedback_id");



ALTER TABLE ONLY "public"."performance_report_tbl"
    ADD CONSTRAINT "performance_report_tbl_pkey" PRIMARY KEY ("report_id");



ALTER TABLE ONLY "public"."role_tbl"
    ADD CONSTRAINT "role_tbl_pkey" PRIMARY KEY ("role_id");



ALTER TABLE ONLY "public"."role_tbl"
    ADD CONSTRAINT "role_tbl_role_name_key" UNIQUE ("role_name");



ALTER TABLE ONLY "public"."scheduled_announcement_tbl"
    ADD CONSTRAINT "scheduled_announcement_tbl_pkey" PRIMARY KEY ("schedule_id");



ALTER TABLE ONLY "public"."system_announcement_tbl"
    ADD CONSTRAINT "system_announcement_tbl_pkey" PRIMARY KEY ("announcement_id");



ALTER TABLE ONLY "public"."system_config_tbl"
    ADD CONSTRAINT "system_config_tbl_config_key_key" UNIQUE ("config_key");



ALTER TABLE ONLY "public"."system_config_tbl"
    ADD CONSTRAINT "system_config_tbl_pkey" PRIMARY KEY ("config_id");



ALTER TABLE ONLY "public"."task_assignment_tbl"
    ADD CONSTRAINT "task_assignment_tbl_pkey" PRIMARY KEY ("assignment_id");



ALTER TABLE ONLY "public"."task_assignment_tbl"
    ADD CONSTRAINT "task_assignment_unique" UNIQUE ("task_id", "employee_id");



ALTER TABLE ONLY "public"."task_attachment_tbl"
    ADD CONSTRAINT "task_attachment_tbl_pkey" PRIMARY KEY ("attachment_id");



ALTER TABLE ONLY "public"."task_attachment_tbl"
    ADD CONSTRAINT "task_attachment_tbl_storage_path_key" UNIQUE ("storage_path");



ALTER TABLE ONLY "public"."task_category_tbl"
    ADD CONSTRAINT "task_category_tbl_category_name_key" UNIQUE ("category_name");



ALTER TABLE ONLY "public"."task_category_tbl"
    ADD CONSTRAINT "task_category_tbl_pkey" PRIMARY KEY ("category_id");



ALTER TABLE ONLY "public"."task_chat_message_tbl"
    ADD CONSTRAINT "task_chat_message_tbl_pkey" PRIMARY KEY ("message_id");



ALTER TABLE ONLY "public"."task_dependency_tbl"
    ADD CONSTRAINT "task_dependency_tbl_pkey" PRIMARY KEY ("dependency_id");



ALTER TABLE ONLY "public"."task_escalation_tbl"
    ADD CONSTRAINT "task_escalation_tbl_pkey" PRIMARY KEY ("escalation_id");



ALTER TABLE ONLY "public"."task_progress_evidence_tbl"
    ADD CONSTRAINT "task_progress_evidence_tbl_pkey" PRIMARY KEY ("evidence_id");



ALTER TABLE ONLY "public"."task_progress_submission_tbl"
    ADD CONSTRAINT "task_progress_submission_tbl_pkey" PRIMARY KEY ("submission_id");



ALTER TABLE ONLY "public"."task_progress_tbl"
    ADD CONSTRAINT "task_progress_tbl_pkey" PRIMARY KEY ("progress_id");



ALTER TABLE ONLY "public"."task_progress_verification_config_tbl"
    ADD CONSTRAINT "task_progress_verification_config_tbl_pkey" PRIMARY KEY ("config_id");



ALTER TABLE ONLY "public"."task_tbl"
    ADD CONSTRAINT "task_tbl_pkey" PRIMARY KEY ("task_id");



ALTER TABLE ONLY "public"."holiday_tbl"
    ADD CONSTRAINT "unique_holiday_date" UNIQUE ("holiday_date");



ALTER TABLE ONLY "public"."kpi_component_tbl"
    ADD CONSTRAINT "unique_kpi_component" UNIQUE ("config_id", "component_name");



ALTER TABLE ONLY "public"."task_dependency_tbl"
    ADD CONSTRAINT "unique_task_dependency" UNIQUE ("prerequisite_task_id", "next_task_id");



ALTER TABLE ONLY "public"."working_hours_tbl"
    ADD CONSTRAINT "unique_working_day" UNIQUE ("day_of_week");



ALTER TABLE ONLY "public"."task_dependency_tbl"
    ADD CONSTRAINT "uq_task_dependency_pair" UNIQUE ("prerequisite_task_id", "next_task_id");



ALTER TABLE ONLY "public"."user_tbl"
    ADD CONSTRAINT "user_tbl_email_key" UNIQUE ("email");



ALTER TABLE ONLY "public"."user_tbl"
    ADD CONSTRAINT "user_tbl_employee_id_key" UNIQUE ("employee_id");



ALTER TABLE ONLY "public"."user_tbl"
    ADD CONSTRAINT "user_tbl_pkey" PRIMARY KEY ("user_id");



ALTER TABLE ONLY "public"."user_tbl"
    ADD CONSTRAINT "user_tbl_username_key" UNIQUE ("username");



ALTER TABLE ONLY "public"."working_hours_tbl"
    ADD CONSTRAINT "working_hours_tbl_pkey" PRIMARY KEY ("working_hours_id");



CREATE INDEX "aepm_investigation_history_idx" ON "public"."investigation_tbl" USING "btree" ("report_id", "created_at" DESC, "investigation_id" DESC);



CREATE INDEX "aepm_message_history_idx" ON "public"."anonymous_message_tbl" USING "btree" ("report_id", "sent_at", "message_id");



CREATE UNIQUE INDEX "aepm_reference_hash_uidx" ON "public"."anonymous_report_tbl" USING "btree" ("reference_hash");



CREATE INDEX "aepm_report_filter_idx" ON "public"."anonymous_report_tbl" USING "btree" ("case_status", "report_category", "submitted_at" DESC);



CREATE INDEX "aepm_report_review_idx" ON "public"."anonymous_report_tbl" USING "btree" ("submitted_at" DESC, "report_id" DESC);



CREATE UNIQUE INDEX "attendance_qr_one_per_myt_day" ON "public"."attendance_qr_code_tbl" USING "btree" (((("created_at" AT TIME ZONE 'Asia/Kuala_Lumpur'::"text"))::"date"));



CREATE INDEX "idx_ai_rec_employee_generated" ON "public"."ai_recommendation_tbl" USING "btree" ("employee_id", "generated_at" DESC);



CREATE INDEX "idx_ai_recommendation_employee" ON "public"."ai_recommendation_tbl" USING "btree" ("employee_id");



CREATE INDEX "idx_ai_snapshot_employee_period" ON "public"."ai_performance_snapshot_tbl" USING "btree" ("employee_id", "period_end" DESC);



CREATE INDEX "idx_anonymous_message_report_id" ON "public"."anonymous_message_tbl" USING "btree" ("report_id");



CREATE INDEX "idx_anonymous_message_report_sent_at" ON "public"."anonymous_message_tbl" USING "btree" ("report_id", "sent_at");



CREATE INDEX "idx_anonymous_report_category" ON "public"."anonymous_report_tbl" USING "btree" ("report_category");



CREATE INDEX "idx_anonymous_report_status" ON "public"."anonymous_report_tbl" USING "btree" ("case_status");



CREATE INDEX "idx_anonymous_report_submitted_at" ON "public"."anonymous_report_tbl" USING "btree" ("submitted_at" DESC);



CREATE INDEX "idx_attendance_employee" ON "public"."attendance_record_tbl" USING "btree" ("employee_id");



CREATE INDEX "idx_chat_attachment_message" ON "public"."chat_attachment_tbl" USING "btree" ("message_id");



CREATE INDEX "idx_chat_conversation_updated" ON "public"."chat_conversation_tbl" USING "btree" ("updated_at" DESC);



CREATE INDEX "idx_chat_member_conversation" ON "public"."chat_member_tbl" USING "btree" ("conversation_id");



CREATE INDEX "idx_chat_member_user" ON "public"."chat_member_tbl" USING "btree" ("user_id");



CREATE INDEX "idx_chat_message_conversation_created" ON "public"."chat_message_tbl" USING "btree" ("conversation_id", "created_at");



CREATE INDEX "idx_chat_message_sender" ON "public"."chat_message_tbl" USING "btree" ("sender_id");



CREATE INDEX "idx_employee_daily_task_employee_date" ON "public"."employee_daily_task_tbl" USING "btree" ("employee_id", "task_date");



CREATE INDEX "idx_employee_daily_task_status" ON "public"."employee_daily_task_tbl" USING "btree" ("employee_id", "task_status");



CREATE INDEX "idx_escalation_employee" ON "public"."task_escalation_tbl" USING "btree" ("employee_id");



CREATE INDEX "idx_escalation_task" ON "public"."task_escalation_tbl" USING "btree" ("task_id");



CREATE INDEX "idx_feedback_employee" ON "public"."performance_feedback_tbl" USING "btree" ("employee_id");



CREATE INDEX "idx_investigation_report_created_at" ON "public"."investigation_tbl" USING "btree" ("report_id", "created_at" DESC);



CREATE INDEX "idx_investigation_report_id" ON "public"."investigation_tbl" USING "btree" ("report_id");



CREATE INDEX "idx_kpi_employee" ON "public"."kpi_result_tbl" USING "btree" ("employee_id");



CREATE INDEX "idx_kpi_period" ON "public"."kpi_result_tbl" USING "btree" ("evaluation_start_date", "evaluation_end_date");



CREATE INDEX "idx_notification_recipient" ON "public"."notification_tbl" USING "btree" ("recipient_id");



CREATE INDEX "idx_notification_unread" ON "public"."notification_tbl" USING "btree" ("recipient_id", "is_read");



CREATE INDEX "idx_progress_task" ON "public"."task_progress_tbl" USING "btree" ("task_id");



CREATE INDEX "idx_task_assignment_employee" ON "public"."task_assignment_tbl" USING "btree" ("employee_id");



CREATE INDEX "idx_task_assignment_task" ON "public"."task_assignment_tbl" USING "btree" ("task_id");



CREATE INDEX "idx_task_attachment_task" ON "public"."task_attachment_tbl" USING "btree" ("task_id");



CREATE INDEX "idx_task_chat_sender" ON "public"."task_chat_message_tbl" USING "btree" ("sender_id");



CREATE INDEX "idx_task_chat_task_created" ON "public"."task_chat_message_tbl" USING "btree" ("task_id", "created_at");



CREATE INDEX "idx_task_due_date" ON "public"."task_tbl" USING "btree" ("due_date");



CREATE INDEX "idx_task_employee" ON "public"."task_tbl" USING "btree" ("assigned_employee_id");



CREATE INDEX "idx_task_manager" ON "public"."task_tbl" USING "btree" ("assigned_by");



CREATE INDEX "idx_task_status" ON "public"."task_tbl" USING "btree" ("task_status");



CREATE INDEX "idx_user_manager" ON "public"."user_tbl" USING "btree" ("manager_id");



CREATE INDEX "idx_user_role" ON "public"."user_tbl" USING "btree" ("role_id");



CREATE UNIQUE INDEX "notification_event_key_unique_idx" ON "public"."notification_tbl" USING "btree" ("event_key");



CREATE INDEX "scheduled_announcement_pending_idx" ON "public"."scheduled_announcement_tbl" USING "btree" ("scheduled_at") WHERE ("status" = 'Pending'::"text");



CREATE INDEX "system_announcement_sender_sent_idx" ON "public"."system_announcement_tbl" USING "btree" ("sender_id", "sent_at" DESC);



CREATE UNIQUE INDEX "uq_anonymous_report_reference_hash" ON "public"."anonymous_report_tbl" USING "btree" ("reference_hash");



CREATE UNIQUE INDEX "uq_task_escalation_once" ON "public"."task_escalation_tbl" USING "btree" ("task_id", "employee_id", "rule_id", "previous_deadline") WHERE (("rule_id" IS NOT NULL) AND ("previous_deadline" IS NOT NULL));



CREATE UNIQUE INDEX "uq_task_level3_once" ON "public"."task_escalation_tbl" USING "btree" ("task_id", "employee_id") WHERE ("current_level" = 3);



CREATE OR REPLACE TRIGGER "aepm_investigation_touch_updated_at" BEFORE UPDATE ON "public"."investigation_tbl" FOR EACH ROW EXECUTE FUNCTION "aepm_anonymous_private"."touch_updated_at"();



CREATE OR REPLACE TRIGGER "aepm_report_touch_updated_at" BEFORE UPDATE ON "public"."anonymous_report_tbl" FOR EACH ROW EXECUTE FUNCTION "aepm_anonymous_private"."touch_updated_at"();



CREATE OR REPLACE TRIGGER "trg_aepm_init_assignment_deadline" BEFORE INSERT ON "public"."task_assignment_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."aepm_init_assignment_deadline"();



CREATE OR REPLACE TRIGGER "trg_anonymous_report_updated_at" BEFORE UPDATE ON "public"."anonymous_report_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."aepm_anonymous_set_updated_at"();



CREATE OR REPLACE TRIGGER "trg_daily_task_before_update" BEFORE UPDATE ON "public"."employee_daily_task_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."aepm_daily_task_before_update"();



CREATE OR REPLACE TRIGGER "trg_dependency_rule_change" AFTER INSERT OR DELETE OR UPDATE ON "public"."task_dependency_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."handle_dependency_rule_change"();



CREATE OR REPLACE TRIGGER "trg_investigation_updated_at" BEFORE UPDATE ON "public"."investigation_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."aepm_anonymous_set_updated_at"();



CREATE OR REPLACE TRIGGER "trg_notify_employee_progress_result" AFTER UPDATE OF "status" ON "public"."task_progress_submission_tbl" FOR EACH ROW WHEN ((("old"."status")::"text" IS DISTINCT FROM ("new"."status")::"text")) EXECUTE FUNCTION "public"."aepm_notify_employee_progress_result"();



CREATE OR REPLACE TRIGGER "trg_notify_holiday_changes" AFTER INSERT OR DELETE OR UPDATE ON "public"."holiday_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."notify_holiday_changes"();



CREATE OR REPLACE TRIGGER "trg_notify_manager_progress_resubmission" AFTER UPDATE OF "status" ON "public"."task_progress_submission_tbl" FOR EACH ROW WHEN (((("old"."status")::"text" = 'Revision Required'::"text") AND (("new"."status")::"text" = 'Pending Manager Review'::"text"))) EXECUTE FUNCTION "public"."aepm_notify_manager_progress_resubmission"();



CREATE OR REPLACE TRIGGER "trg_notify_manager_progress_submission" AFTER INSERT ON "public"."task_progress_submission_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."aepm_notify_manager_progress_submission"();



CREATE OR REPLACE TRIGGER "trg_notify_task_cancelled" AFTER UPDATE OF "task_status" ON "public"."task_tbl" FOR EACH ROW WHEN ((("old"."task_status")::"text" IS DISTINCT FROM ("new"."task_status")::"text")) EXECUTE FUNCTION "public"."notify_task_cancelled"();



CREATE OR REPLACE TRIGGER "trg_notify_working_hours_changes" AFTER UPDATE ON "public"."working_hours_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."notify_working_hours_changes"();



CREATE OR REPLACE TRIGGER "trg_task_dependency_completion" AFTER UPDATE OF "task_status" ON "public"."task_tbl" FOR EACH ROW EXECUTE FUNCTION "public"."handle_completed_prerequisite_task"();



ALTER TABLE ONLY "public"."aepm_deadline_state_tbl"
    ADD CONSTRAINT "aepm_deadline_state_tbl_task_id_fkey" FOREIGN KEY ("task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."ai_config_tbl"
    ADD CONSTRAINT "ai_config_tbl_updated_by_fkey" FOREIGN KEY ("updated_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."ai_performance_snapshot_tbl"
    ADD CONSTRAINT "ai_performance_snapshot_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."ai_recommendation_tbl"
    ADD CONSTRAINT "ai_recommendation_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."ai_recommendation_tbl"
    ADD CONSTRAINT "ai_recommendation_tbl_kpi_result_id_fkey" FOREIGN KEY ("kpi_result_id") REFERENCES "public"."kpi_result_tbl"("result_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."ai_recommendation_tbl"
    ADD CONSTRAINT "ai_recommendation_tbl_requested_by_fkey" FOREIGN KEY ("requested_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."announcement_attachment_tbl"
    ADD CONSTRAINT "announcement_attachment_tbl_announcement_id_fkey" FOREIGN KEY ("announcement_id") REFERENCES "public"."system_announcement_tbl"("announcement_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."announcement_link_tbl"
    ADD CONSTRAINT "announcement_link_tbl_announcement_id_fkey" FOREIGN KEY ("announcement_id") REFERENCES "public"."system_announcement_tbl"("announcement_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."anonymous_message_tbl"
    ADD CONSTRAINT "anonymous_message_tbl_report_id_fkey" FOREIGN KEY ("report_id") REFERENCES "public"."anonymous_report_tbl"("report_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."anonymous_message_tbl"
    ADD CONSTRAINT "anonymous_message_tbl_sender_admin_id_fkey" FOREIGN KEY ("sender_admin_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."attendance_qr_code_tbl"
    ADD CONSTRAINT "attendance_qr_code_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."attendance_record_tbl"
    ADD CONSTRAINT "attendance_record_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."attendance_record_tbl"
    ADD CONSTRAINT "attendance_record_tbl_qr_id_fkey" FOREIGN KEY ("qr_id") REFERENCES "public"."attendance_qr_code_tbl"("qr_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."chat_attachment_tbl"
    ADD CONSTRAINT "chat_attachment_tbl_message_id_fkey" FOREIGN KEY ("message_id") REFERENCES "public"."chat_message_tbl"("message_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."chat_attachment_tbl"
    ADD CONSTRAINT "chat_attachment_tbl_uploaded_by_fkey" FOREIGN KEY ("uploaded_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."chat_conversation_tbl"
    ADD CONSTRAINT "chat_conversation_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."chat_member_tbl"
    ADD CONSTRAINT "chat_member_tbl_conversation_id_fkey" FOREIGN KEY ("conversation_id") REFERENCES "public"."chat_conversation_tbl"("conversation_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."chat_member_tbl"
    ADD CONSTRAINT "chat_member_tbl_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."chat_message_tbl"
    ADD CONSTRAINT "chat_message_tbl_conversation_id_fkey" FOREIGN KEY ("conversation_id") REFERENCES "public"."chat_conversation_tbl"("conversation_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."chat_message_tbl"
    ADD CONSTRAINT "chat_message_tbl_reply_to_message_id_fkey" FOREIGN KEY ("reply_to_message_id") REFERENCES "public"."chat_message_tbl"("message_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."chat_message_tbl"
    ADD CONSTRAINT "chat_message_tbl_sender_id_fkey" FOREIGN KEY ("sender_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."deadline_config"
    ADD CONSTRAINT "deadline_config_updated_by_fkey" FOREIGN KEY ("updated_by") REFERENCES "public"."user_tbl"("user_id");



ALTER TABLE ONLY "public"."employee_daily_task_tbl"
    ADD CONSTRAINT "employee_daily_task_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."escalation_rule_tbl"
    ADD CONSTRAINT "escalation_rule_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."extension_request_tbl"
    ADD CONSTRAINT "extension_request_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."extension_request_tbl"
    ADD CONSTRAINT "extension_request_tbl_reviewed_by_fkey" FOREIGN KEY ("reviewed_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."extension_request_tbl"
    ADD CONSTRAINT "extension_request_tbl_task_id_fkey" FOREIGN KEY ("task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."holiday_tbl"
    ADD CONSTRAINT "holiday_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."investigation_tbl"
    ADD CONSTRAINT "investigation_tbl_administrator_id_fkey" FOREIGN KEY ("administrator_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."investigation_tbl"
    ADD CONSTRAINT "investigation_tbl_report_id_fkey" FOREIGN KEY ("report_id") REFERENCES "public"."anonymous_report_tbl"("report_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."kpi_component_tbl"
    ADD CONSTRAINT "kpi_component_tbl_config_id_fkey" FOREIGN KEY ("config_id") REFERENCES "public"."kpi_config_tbl"("config_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."kpi_config_tbl"
    ADD CONSTRAINT "kpi_config_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."kpi_result_tbl"
    ADD CONSTRAINT "kpi_result_tbl_config_id_fkey" FOREIGN KEY ("config_id") REFERENCES "public"."kpi_config_tbl"("config_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."kpi_result_tbl"
    ADD CONSTRAINT "kpi_result_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."notification_tbl"
    ADD CONSTRAINT "notification_progress_submission_fk" FOREIGN KEY ("related_progress_submission_id") REFERENCES "public"."task_progress_submission_tbl"("submission_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."notification_rule_tbl"
    ADD CONSTRAINT "notification_rule_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."notification_rule_tbl"
    ADD CONSTRAINT "notification_rule_tbl_template_id_fkey" FOREIGN KEY ("template_id") REFERENCES "public"."notification_template_tbl"("template_id") ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."notification_tbl"
    ADD CONSTRAINT "notification_tbl_recipient_id_fkey" FOREIGN KEY ("recipient_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."notification_tbl"
    ADD CONSTRAINT "notification_tbl_related_escalation_id_fkey" FOREIGN KEY ("related_escalation_id") REFERENCES "public"."task_escalation_tbl"("escalation_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."notification_tbl"
    ADD CONSTRAINT "notification_tbl_related_task_id_fkey" FOREIGN KEY ("related_task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."notification_template_tbl"
    ADD CONSTRAINT "notification_template_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."performance_feedback_tbl"
    ADD CONSTRAINT "performance_feedback_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."performance_feedback_tbl"
    ADD CONSTRAINT "performance_feedback_tbl_manager_id_fkey" FOREIGN KEY ("manager_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."performance_feedback_tbl"
    ADD CONSTRAINT "performance_feedback_tbl_result_id_fkey" FOREIGN KEY ("result_id") REFERENCES "public"."kpi_result_tbl"("result_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."performance_report_tbl"
    ADD CONSTRAINT "performance_report_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."performance_report_tbl"
    ADD CONSTRAINT "performance_report_tbl_generated_by_fkey" FOREIGN KEY ("generated_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."scheduled_announcement_tbl"
    ADD CONSTRAINT "scheduled_announcement_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id");



ALTER TABLE ONLY "public"."scheduled_announcement_tbl"
    ADD CONSTRAINT "scheduled_announcement_tbl_template_id_fkey" FOREIGN KEY ("template_id") REFERENCES "public"."notification_template_tbl"("template_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."system_announcement_tbl"
    ADD CONSTRAINT "system_announcement_tbl_sender_id_fkey" FOREIGN KEY ("sender_id") REFERENCES "public"."user_tbl"("user_id");



ALTER TABLE ONLY "public"."system_config_tbl"
    ADD CONSTRAINT "system_config_tbl_updated_by_fkey" FOREIGN KEY ("updated_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_assignment_tbl"
    ADD CONSTRAINT "task_assignment_tbl_assigned_by_fkey" FOREIGN KEY ("assigned_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_assignment_tbl"
    ADD CONSTRAINT "task_assignment_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_assignment_tbl"
    ADD CONSTRAINT "task_assignment_tbl_task_id_fkey" FOREIGN KEY ("task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_attachment_tbl"
    ADD CONSTRAINT "task_attachment_tbl_task_id_fkey" FOREIGN KEY ("task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_attachment_tbl"
    ADD CONSTRAINT "task_attachment_tbl_uploaded_by_fkey" FOREIGN KEY ("uploaded_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_category_tbl"
    ADD CONSTRAINT "task_category_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_chat_message_tbl"
    ADD CONSTRAINT "task_chat_message_tbl_sender_id_fkey" FOREIGN KEY ("sender_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_chat_message_tbl"
    ADD CONSTRAINT "task_chat_message_tbl_task_id_fkey" FOREIGN KEY ("task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_dependency_tbl"
    ADD CONSTRAINT "task_dependency_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_dependency_tbl"
    ADD CONSTRAINT "task_dependency_tbl_next_task_id_fkey" FOREIGN KEY ("next_task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_dependency_tbl"
    ADD CONSTRAINT "task_dependency_tbl_prerequisite_task_id_fkey" FOREIGN KEY ("prerequisite_task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_escalation_tbl"
    ADD CONSTRAINT "task_escalation_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_escalation_tbl"
    ADD CONSTRAINT "task_escalation_tbl_rule_id_fkey" FOREIGN KEY ("rule_id") REFERENCES "public"."escalation_rule_tbl"("rule_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_escalation_tbl"
    ADD CONSTRAINT "task_escalation_tbl_task_id_fkey" FOREIGN KEY ("task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_progress_evidence_tbl"
    ADD CONSTRAINT "task_progress_evidence_tbl_submission_id_fkey" FOREIGN KEY ("submission_id") REFERENCES "public"."task_progress_submission_tbl"("submission_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_progress_evidence_tbl"
    ADD CONSTRAINT "task_progress_evidence_tbl_uploaded_by_fkey" FOREIGN KEY ("uploaded_by") REFERENCES "public"."user_tbl"("user_id");



ALTER TABLE ONLY "public"."task_progress_submission_tbl"
    ADD CONSTRAINT "task_progress_submission_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id");



ALTER TABLE ONLY "public"."task_progress_submission_tbl"
    ADD CONSTRAINT "task_progress_submission_tbl_reviewed_by_fkey" FOREIGN KEY ("reviewed_by") REFERENCES "public"."user_tbl"("user_id");



ALTER TABLE ONLY "public"."task_progress_submission_tbl"
    ADD CONSTRAINT "task_progress_submission_tbl_task_id_fkey" FOREIGN KEY ("task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_progress_tbl"
    ADD CONSTRAINT "task_progress_tbl_employee_id_fkey" FOREIGN KEY ("employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_progress_tbl"
    ADD CONSTRAINT "task_progress_tbl_task_id_fkey" FOREIGN KEY ("task_id") REFERENCES "public"."task_tbl"("task_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."task_tbl"
    ADD CONSTRAINT "task_tbl_assigned_by_fkey" FOREIGN KEY ("assigned_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_tbl"
    ADD CONSTRAINT "task_tbl_assigned_employee_id_fkey" FOREIGN KEY ("assigned_employee_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_tbl"
    ADD CONSTRAINT "task_tbl_category_id_fkey" FOREIGN KEY ("category_id") REFERENCES "public"."task_category_tbl"("category_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."task_tbl"
    ADD CONSTRAINT "task_tbl_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."user_tbl"
    ADD CONSTRAINT "user_tbl_manager_id_fkey" FOREIGN KEY ("manager_id") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."user_tbl"
    ADD CONSTRAINT "user_tbl_role_id_fkey" FOREIGN KEY ("role_id") REFERENCES "public"."role_tbl"("role_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."user_tbl"
    ADD CONSTRAINT "user_tbl_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."working_hours_tbl"
    ADD CONSTRAINT "working_hours_tbl_updated_by_fkey" FOREIGN KEY ("updated_by") REFERENCES "public"."user_tbl"("user_id") ON DELETE SET NULL;



CREATE POLICY "Active admins manage notification rules" ON "public"."notification_rule_tbl" TO "authenticated" USING ("public"."can_manage_notification_settings"()) WITH CHECK ("public"."can_manage_notification_settings"());



CREATE POLICY "Active admins manage notification templates" ON "public"."notification_template_tbl" TO "authenticated" USING ("public"."can_manage_notification_settings"()) WITH CHECK ("public"."can_manage_notification_settings"());



CREATE POLICY "Admin can create notifications" ON "public"."notification_tbl" FOR INSERT TO "authenticated" WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admin can delete escalation rules" ON "public"."escalation_rule_tbl" FOR DELETE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("u"."role_id" = 1) AND (("u"."account_status")::"text" = 'Active'::"text")))));



CREATE POLICY "Admin can insert escalation rules" ON "public"."escalation_rule_tbl" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("u"."role_id" = 1) AND (("u"."account_status")::"text" = 'Active'::"text")))));



CREATE POLICY "Admin can insert task escalations" ON "public"."task_escalation_tbl" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."is_admin"() AS "is_admin"));



CREATE POLICY "Admin can read escalation rules" ON "public"."escalation_rule_tbl" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("u"."role_id" = 1) AND (("u"."account_status")::"text" = 'Active'::"text")))));



CREATE POLICY "Admin can read task escalations" ON "public"."task_escalation_tbl" FOR SELECT TO "authenticated" USING (( SELECT "public"."is_admin"() AS "is_admin"));



CREATE POLICY "Admin can update escalation rules" ON "public"."escalation_rule_tbl" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("u"."role_id" = 1) AND (("u"."account_status")::"text" = 'Active'::"text"))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("u"."role_id" = 1) AND (("u"."account_status")::"text" = 'Active'::"text")))));



CREATE POLICY "Administrators can read all users" ON "public"."user_tbl" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Administrators can update all users" ON "public"."user_tbl" FOR UPDATE TO "authenticated" USING ("public"."is_admin"()) WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admins can create task dependencies" ON "public"."task_dependency_tbl" FOR INSERT TO "authenticated" WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admins can delete task categories" ON "public"."task_category_tbl" FOR DELETE TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can delete task dependencies" ON "public"."task_dependency_tbl" FOR DELETE TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can insert task categories" ON "public"."task_category_tbl" FOR INSERT TO "authenticated" WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admins can manage KPI components" ON "public"."kpi_component_tbl" TO "authenticated" USING ("public"."is_admin"()) WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admins can manage KPI configurations" ON "public"."kpi_config_tbl" TO "authenticated" USING ("public"."is_admin"()) WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admins can manage KPI results" ON "public"."kpi_result_tbl" TO "authenticated" USING ("public"."is_admin"()) WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admins can update task categories" ON "public"."task_category_tbl" FOR UPDATE TO "authenticated" USING ("public"."is_admin"()) WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admins can update task dependencies" ON "public"."task_dependency_tbl" FOR UPDATE TO "authenticated" USING ("public"."is_admin"()) WITH CHECK ("public"."is_admin"());



CREATE POLICY "Admins can view all performance feedback" ON "public"."performance_feedback_tbl" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can view all task progress" ON "public"."task_progress_tbl" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can view all tasks" ON "public"."task_tbl" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can view task categories" ON "public"."task_category_tbl" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins can view task dependencies" ON "public"."task_dependency_tbl" FOR SELECT TO "authenticated" USING ("public"."is_admin"());



CREATE POLICY "Admins read own scheduled announcements" ON "public"."scheduled_announcement_tbl" FOR SELECT TO "authenticated" USING ((("created_by" = "auth"."uid"()) AND "public"."can_manage_notification_settings"()));



CREATE POLICY "Authenticated users can read roles" ON "public"."role_tbl" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "Authenticated users can view active KPI components" ON "public"."kpi_component_tbl" FOR SELECT TO "authenticated" USING (((("component_status")::"text" = 'Active'::"text") OR "public"."is_admin"()));



CREATE POLICY "Authenticated users can view active KPI configurations" ON "public"."kpi_config_tbl" FOR SELECT TO "authenticated" USING (((("config_status")::"text" = 'Active'::"text") OR "public"."is_admin"()));



CREATE POLICY "Authenticated users can view active dependencies" ON "public"."task_dependency_tbl" FOR SELECT TO "authenticated" USING (((("rule_status")::"text" = 'Active'::"text") OR "public"."is_admin"()));



CREATE POLICY "Employee can read own escalations" ON "public"."task_escalation_tbl" FOR SELECT TO "authenticated" USING (("employee_id" = "auth"."uid"()));



CREATE POLICY "Employee can read own task escalations" ON "public"."task_escalation_tbl" FOR SELECT TO "authenticated" USING (("employee_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Employees can insert own task progress" ON "public"."task_progress_tbl" FOR INSERT TO "authenticated" WITH CHECK (("employee_id" = "auth"."uid"()));



CREATE POLICY "Employees can update own tasks" ON "public"."task_tbl" FOR UPDATE TO "authenticated" USING (("assigned_employee_id" = "auth"."uid"())) WITH CHECK (("assigned_employee_id" = "auth"."uid"()));



CREATE POLICY "Employees can view active task categories" ON "public"."task_category_tbl" FOR SELECT TO "authenticated" USING ((("category_status")::"text" = 'Active'::"text"));



CREATE POLICY "Employees can view own KPI results" ON "public"."kpi_result_tbl" FOR SELECT TO "authenticated" USING (("employee_id" = "auth"."uid"()));



CREATE POLICY "Employees can view own performance feedback" ON "public"."performance_feedback_tbl" FOR SELECT TO "authenticated" USING (("employee_id" = "auth"."uid"()));



CREATE POLICY "Employees can view own task progress" ON "public"."task_progress_tbl" FOR SELECT TO "authenticated" USING (("employee_id" = "auth"."uid"()));



CREATE POLICY "Employees can view own tasks" ON "public"."task_tbl" FOR SELECT TO "authenticated" USING (("assigned_employee_id" = "auth"."uid"()));



CREATE POLICY "Manager can notify assigned employees" ON "public"."notification_tbl" FOR INSERT TO "authenticated" WITH CHECK (((("notification_type")::"text" = ANY ((ARRAY['TASK_ASSIGNED'::character varying, 'TASK_UPDATED'::character varying])::"text"[])) AND ("related_task_id" IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM "public"."task_tbl" "t"
  WHERE (("t"."task_id" = "notification_tbl"."related_task_id") AND ("t"."assigned_employee_id" = "notification_tbl"."recipient_id") AND ("t"."assigned_by" = "auth"."uid"())))) AND (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 2))))));



CREATE POLICY "Manager can read assigned employee escalations" ON "public"."task_escalation_tbl" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM ("public"."task_tbl" "t"
     JOIN "public"."user_tbl" "u" ON (("u"."user_id" = "t"."assigned_employee_id")))
  WHERE (("t"."task_id" = "task_escalation_tbl"."task_id") AND ("u"."manager_id" = "auth"."uid"())))));



CREATE POLICY "Manager can read escalation rules" ON "public"."escalation_rule_tbl" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("u"."role_id" = 2) AND (("u"."account_status")::"text" = 'Active'::"text")))));



CREATE POLICY "Managers can create performance feedback" ON "public"."performance_feedback_tbl" FOR INSERT TO "authenticated" WITH CHECK (("public"."is_manager"() AND ("manager_id" = "auth"."uid"()) AND (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "performance_feedback_tbl"."employee_id") AND ("u"."manager_id" = "auth"."uid"()))))));



CREATE POLICY "Managers can create tasks" ON "public"."task_tbl" FOR INSERT TO "authenticated" WITH CHECK (("public"."is_manager"() AND ("assigned_by" = "auth"."uid"()) AND ("created_by" = "auth"."uid"())));



CREATE POLICY "Managers can read own team member escalations" ON "public"."task_escalation_tbl" FOR SELECT TO "authenticated" USING ("public"."aepm_can_read_team_escalation"("task_id", "employee_id"));



CREATE POLICY "Managers can update own managed tasks" ON "public"."task_tbl" FOR UPDATE TO "authenticated" USING (("public"."is_manager"() AND (("assigned_by" = "auth"."uid"()) OR ("created_by" = "auth"."uid"())))) WITH CHECK (("public"."is_manager"() AND (("assigned_by" = "auth"."uid"()) OR ("created_by" = "auth"."uid"()))));



CREATE POLICY "Managers can update own supervised performance feedback" ON "public"."performance_feedback_tbl" FOR UPDATE TO "authenticated" USING ((("manager_id" = ( SELECT "auth"."uid"() AS "uid")) AND (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "m"
  WHERE (("m"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("m"."role_id" = 2)))) AND (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "employee"
  WHERE (("employee"."user_id" = "performance_feedback_tbl"."employee_id") AND ("employee"."manager_id" = ( SELECT "auth"."uid"() AS "uid"))))))) WITH CHECK ((("manager_id" = ( SELECT "auth"."uid"() AS "uid")) AND (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "m"
  WHERE (("m"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("m"."role_id" = 2)))) AND (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "employee"
  WHERE (("employee"."user_id" = "performance_feedback_tbl"."employee_id") AND ("employee"."manager_id" = ( SELECT "auth"."uid"() AS "uid")))))));



CREATE POLICY "Managers can view active employees" ON "public"."user_tbl" FOR SELECT TO "authenticated" USING (("public"."is_manager"() AND ("role_id" = 3) AND (("account_status")::"text" = 'Active'::"text")));



CREATE POLICY "Managers can view active task categories" ON "public"."task_category_tbl" FOR SELECT TO "authenticated" USING (("public"."is_manager"() AND (("category_status")::"text" = 'Active'::"text")));



CREATE POLICY "Managers can view managed task progress" ON "public"."task_progress_tbl" FOR SELECT TO "authenticated" USING (("public"."is_manager"() AND (EXISTS ( SELECT 1
   FROM "public"."task_tbl" "t"
  WHERE (("t"."task_id" = "task_progress_tbl"."task_id") AND (("t"."assigned_by" = "auth"."uid"()) OR ("t"."created_by" = "auth"."uid"())))))));



CREATE POLICY "Managers can view own managed tasks" ON "public"."task_tbl" FOR SELECT TO "authenticated" USING (("public"."is_manager"() AND (("assigned_by" = "auth"."uid"()) OR ("created_by" = "auth"."uid"()))));



CREATE POLICY "Managers can view performance feedback" ON "public"."performance_feedback_tbl" FOR SELECT TO "authenticated" USING (("public"."is_manager"() AND (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "performance_feedback_tbl"."employee_id") AND ("u"."manager_id" = "auth"."uid"()))))));



CREATE POLICY "Managers can view supervised employee KPI results" ON "public"."kpi_result_tbl" FOR SELECT TO "authenticated" USING (("public"."is_manager"() AND (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "kpi_result_tbl"."employee_id") AND ("u"."manager_id" = "auth"."uid"()))))));



CREATE POLICY "Read permitted announcement attachments" ON "public"."announcement_attachment_tbl" FOR SELECT TO "authenticated" USING ("public"."can_read_system_announcement"("announcement_id"));



CREATE POLICY "Read permitted announcement links" ON "public"."announcement_link_tbl" FOR SELECT TO "authenticated" USING ("public"."can_read_system_announcement"("announcement_id"));



CREATE POLICY "Team members can view assigned tasks" ON "public"."task_tbl" FOR SELECT TO "authenticated" USING (((("assignment_type")::"text" = 'TEAM'::"text") AND "public"."aepm_is_current_task_member"("task_id")));



CREATE POLICY "Users can create own profile" ON "public"."user_tbl" FOR INSERT TO "authenticated" WITH CHECK (("user_id" = "auth"."uid"()));



CREATE POLICY "Users can read own notifications" ON "public"."notification_tbl" FOR SELECT TO "authenticated" USING (("recipient_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Users can read own profile" ON "public"."user_tbl" FOR SELECT TO "authenticated" USING (("user_id" = "auth"."uid"()));



CREATE POLICY "Users can update own notifications" ON "public"."notification_tbl" FOR UPDATE TO "authenticated" USING (("recipient_id" = ( SELECT "auth"."uid"() AS "uid"))) WITH CHECK (("recipient_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Users can update own profile" ON "public"."user_tbl" FOR UPDATE TO "authenticated" USING (("user_id" = "auth"."uid"())) WITH CHECK (("user_id" = "auth"."uid"()));



CREATE POLICY "aepm_admin_create_qr" ON "public"."attendance_qr_code_tbl" FOR INSERT TO "authenticated" WITH CHECK (((( SELECT "public"."aepm_current_role_id"() AS "aepm_current_role_id") = 1) AND ("created_by" = ( SELECT "auth"."uid"() AS "uid")) AND (("status")::"text" = 'Active'::"text") AND ("expires_at" > "now"())));



CREATE POLICY "aepm_admin_view_qr" ON "public"."attendance_qr_code_tbl" FOR SELECT TO "authenticated" USING ((( SELECT "public"."aepm_current_role_id"() AS "aepm_current_role_id") = 1));



ALTER TABLE "public"."aepm_deadline_state_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "aepm_manager_insert_ai_recommendations" ON "public"."ai_recommendation_tbl" FOR INSERT TO "authenticated" WITH CHECK ((("requested_by" = "auth"."uid"()) AND (EXISTS ( SELECT 1
   FROM ("public"."user_tbl" "manager"
     JOIN "public"."user_tbl" "employee" ON (("employee"."manager_id" = "manager"."user_id")))
  WHERE (("manager"."user_id" = "auth"."uid"()) AND ("manager"."role_id" = 2) AND ("employee"."user_id" = "ai_recommendation_tbl"."employee_id") AND ("employee"."role_id" = 3)))) AND (EXISTS ( SELECT 1
   FROM "public"."kpi_result_tbl" "k"
  WHERE (("k"."result_id" = "ai_recommendation_tbl"."kpi_result_id") AND ("k"."employee_id" = "ai_recommendation_tbl"."employee_id") AND ("k"."evaluation_start_date" = "ai_recommendation_tbl"."period_start") AND ("k"."evaluation_end_date" = "ai_recommendation_tbl"."period_end"))))));



CREATE POLICY "aepm_manager_select_ai_recommendations" ON "public"."ai_recommendation_tbl" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM ("public"."user_tbl" "manager"
     JOIN "public"."user_tbl" "employee" ON (("employee"."manager_id" = "manager"."user_id")))
  WHERE (("manager"."user_id" = "auth"."uid"()) AND ("manager"."role_id" = 2) AND ("employee"."user_id" = "ai_recommendation_tbl"."employee_id")))));



CREATE POLICY "aepm_view_attendance" ON "public"."attendance_record_tbl" FOR SELECT TO "authenticated" USING (((( SELECT "public"."aepm_current_role_id"() AS "aepm_current_role_id") = 1) OR ("employee_id" = ( SELECT "auth"."uid"() AS "uid")) OR ((( SELECT "public"."aepm_current_role_id"() AS "aepm_current_role_id") = 2) AND "public"."aepm_can_view_attendance"("employee_id"))));



CREATE POLICY "ai_config_settings_admin_update_v1" ON "public"."ai_config_tbl" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 1))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 1)))));



CREATE POLICY "ai_config_settings_read_v1" ON "public"."ai_config_tbl" FOR SELECT TO "authenticated" USING (true);



ALTER TABLE "public"."ai_config_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."ai_performance_snapshot_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."ai_recommendation_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "ai_snapshot_manager_insert_v1" ON "public"."ai_performance_snapshot_tbl" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM ("public"."user_tbl" "manager"
     JOIN "public"."user_tbl" "employee" ON (("employee"."manager_id" = "manager"."user_id")))
  WHERE (("manager"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("manager"."role_id" = 2) AND ("employee"."user_id" = "ai_performance_snapshot_tbl"."employee_id")))));



CREATE POLICY "ai_snapshot_manager_select_v1" ON "public"."ai_performance_snapshot_tbl" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM ("public"."user_tbl" "manager"
     JOIN "public"."user_tbl" "employee" ON (("employee"."manager_id" = "manager"."user_id")))
  WHERE (("manager"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("manager"."role_id" = 2) AND ("employee"."user_id" = "ai_performance_snapshot_tbl"."employee_id")))));



CREATE POLICY "ai_snapshot_manager_update_v1" ON "public"."ai_performance_snapshot_tbl" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM ("public"."user_tbl" "manager"
     JOIN "public"."user_tbl" "employee" ON (("employee"."manager_id" = "manager"."user_id")))
  WHERE (("manager"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("manager"."role_id" = 2) AND ("employee"."user_id" = "ai_performance_snapshot_tbl"."employee_id"))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM ("public"."user_tbl" "manager"
     JOIN "public"."user_tbl" "employee" ON (("employee"."manager_id" = "manager"."user_id")))
  WHERE (("manager"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("manager"."role_id" = 2) AND ("employee"."user_id" = "ai_performance_snapshot_tbl"."employee_id")))));



ALTER TABLE "public"."announcement_attachment_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."announcement_link_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "announcement_sender_select" ON "public"."system_announcement_tbl" FOR SELECT TO "authenticated" USING ((("sender_id" = ( SELECT "auth"."uid"() AS "uid")) AND "public"."is_admin"()));



CREATE POLICY "anonymous_investigation_rpc_only" ON "public"."investigation_tbl" AS RESTRICTIVE USING (false) WITH CHECK (false);



CREATE POLICY "anonymous_message_rpc_only" ON "public"."anonymous_message_tbl" AS RESTRICTIVE USING (false) WITH CHECK (false);



ALTER TABLE "public"."anonymous_message_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "anonymous_report_rpc_only" ON "public"."anonymous_report_tbl" AS RESTRICTIVE USING (false) WITH CHECK (false);



ALTER TABLE "public"."anonymous_report_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."attendance_qr_code_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."attendance_record_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "chat_attachment_select_member" ON "public"."chat_attachment_tbl" FOR SELECT TO "authenticated" USING ("public"."aepm_chat_can_access_message"("message_id"));



ALTER TABLE "public"."chat_attachment_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "chat_conversation_select_member" ON "public"."chat_conversation_tbl" FOR SELECT TO "authenticated" USING ("public"."aepm_chat_is_member"("conversation_id"));



ALTER TABLE "public"."chat_conversation_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "chat_member_select_conversation_member" ON "public"."chat_member_tbl" FOR SELECT TO "authenticated" USING ("public"."aepm_chat_is_member"("conversation_id"));



ALTER TABLE "public"."chat_member_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "chat_message_select_member" ON "public"."chat_message_tbl" FOR SELECT TO "authenticated" USING ("public"."aepm_chat_is_member"("conversation_id"));



ALTER TABLE "public"."chat_message_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "daily_task_employee_delete" ON "public"."employee_daily_task_tbl" FOR DELETE TO "authenticated" USING ((("employee_id" = "auth"."uid"()) AND ("public"."aepm_current_role_id"() = 3)));



CREATE POLICY "daily_task_employee_insert" ON "public"."employee_daily_task_tbl" FOR INSERT TO "authenticated" WITH CHECK ((("employee_id" = "auth"."uid"()) AND ("public"."aepm_current_role_id"() = 3)));



CREATE POLICY "daily_task_employee_select" ON "public"."employee_daily_task_tbl" FOR SELECT TO "authenticated" USING ((("employee_id" = "auth"."uid"()) AND ("public"."aepm_current_role_id"() = 3)));



CREATE POLICY "daily_task_employee_update" ON "public"."employee_daily_task_tbl" FOR UPDATE TO "authenticated" USING ((("employee_id" = "auth"."uid"()) AND ("public"."aepm_current_role_id"() = 3))) WITH CHECK ((("employee_id" = "auth"."uid"()) AND ("public"."aepm_current_role_id"() = 3)));



ALTER TABLE "public"."deadline_config" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "deadline_config_admin_update" ON "public"."deadline_config" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 1) AND (("u"."account_status")::"text" = 'Active'::"text"))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 1) AND (("u"."account_status")::"text" = 'Active'::"text")))));



CREATE POLICY "deadline_config_read" ON "public"."deadline_config" FOR SELECT TO "authenticated" USING (true);



ALTER TABLE "public"."employee_daily_task_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "employee_insert_own_progress_evidence" ON "public"."task_progress_evidence_tbl" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."task_progress_submission_tbl" "s"
  WHERE (("s"."submission_id" = "task_progress_evidence_tbl"."submission_id") AND ("s"."employee_id" = "auth"."uid"())))));



CREATE POLICY "employee_insert_own_progress_submission" ON "public"."task_progress_submission_tbl" FOR INSERT TO "authenticated" WITH CHECK (("employee_id" = "auth"."uid"()));



CREATE POLICY "employee_read_own_ai_recommendations" ON "public"."ai_recommendation_tbl" FOR SELECT TO "authenticated" USING ((("employee_id" = ( SELECT "auth"."uid"() AS "uid")) AND (("status")::"text" = ANY ((ARRAY['Generated'::character varying, 'Viewed'::character varying])::"text"[]))));



CREATE POLICY "employee_select_own_progress_evidence" ON "public"."task_progress_evidence_tbl" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."task_progress_submission_tbl" "s"
  WHERE (("s"."submission_id" = "task_progress_evidence_tbl"."submission_id") AND ("s"."employee_id" = "auth"."uid"())))));



CREATE POLICY "employee_select_own_progress_submission" ON "public"."task_progress_submission_tbl" FOR SELECT TO "authenticated" USING (("employee_id" = "auth"."uid"()));



ALTER TABLE "public"."escalation_rule_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."extension_request_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "holiday_delete_admin_policy" ON "public"."holiday_tbl" FOR DELETE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl"
  WHERE (("user_tbl"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("user_tbl"."role_id" = 1) AND (("user_tbl"."account_status")::"text" = 'Active'::"text")))));



CREATE POLICY "holiday_insert_admin_policy" ON "public"."holiday_tbl" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."user_tbl"
  WHERE (("user_tbl"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("user_tbl"."role_id" = 1) AND (("user_tbl"."account_status")::"text" = 'Active'::"text")))));



CREATE POLICY "holiday_select_policy" ON "public"."holiday_tbl" FOR SELECT TO "authenticated" USING (true);



ALTER TABLE "public"."holiday_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "holiday_update_admin_policy" ON "public"."holiday_tbl" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl"
  WHERE (("user_tbl"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("user_tbl"."role_id" = 1) AND (("user_tbl"."account_status")::"text" = 'Active'::"text"))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."user_tbl"
  WHERE (("user_tbl"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("user_tbl"."role_id" = 1) AND (("user_tbl"."account_status")::"text" = 'Active'::"text")))));



ALTER TABLE "public"."investigation_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."kpi_component_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."kpi_config_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."kpi_result_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "manager_select_employee_progress_evidence" ON "public"."task_progress_evidence_tbl" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM ("public"."task_progress_submission_tbl" "s"
     JOIN "public"."user_tbl" "u" ON (("u"."user_id" = "s"."employee_id")))
  WHERE (("s"."submission_id" = "task_progress_evidence_tbl"."submission_id") AND ("u"."manager_id" = "auth"."uid"())))));



CREATE POLICY "manager_select_employee_progress_submission" ON "public"."task_progress_submission_tbl" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "task_progress_submission_tbl"."employee_id") AND ("u"."manager_id" = "auth"."uid"())))));



CREATE POLICY "manager_update_employee_progress_submission" ON "public"."task_progress_submission_tbl" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "task_progress_submission_tbl"."employee_id") AND ("u"."manager_id" = "auth"."uid"()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "task_progress_submission_tbl"."employee_id") AND ("u"."manager_id" = "auth"."uid"())))));



ALTER TABLE "public"."notification_rule_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."notification_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."notification_template_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."performance_feedback_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."performance_report_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."role_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."scheduled_announcement_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."system_announcement_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."system_config_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "task_assignment_insert" ON "public"."task_assignment_tbl" FOR INSERT TO "authenticated" WITH CHECK (((EXISTS ( SELECT 1
   FROM "public"."task_tbl" "t"
  WHERE (("t"."task_id" = "task_assignment_tbl"."task_id") AND (("t"."assigned_by" = "auth"."uid"()) OR ("t"."created_by" = "auth"."uid"()))))) OR (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 1))))));



CREATE POLICY "task_assignment_select" ON "public"."task_assignment_tbl" FOR SELECT TO "authenticated" USING ((("employee_id" = "auth"."uid"()) OR (EXISTS ( SELECT 1
   FROM "public"."task_tbl" "t"
  WHERE (("t"."task_id" = "task_assignment_tbl"."task_id") AND (("t"."assigned_by" = "auth"."uid"()) OR ("t"."created_by" = "auth"."uid"()))))) OR (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 1))))));



ALTER TABLE "public"."task_assignment_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "task_assignment_update" ON "public"."task_assignment_tbl" FOR UPDATE TO "authenticated" USING ((("employee_id" = "auth"."uid"()) OR (EXISTS ( SELECT 1
   FROM "public"."task_tbl" "t"
  WHERE (("t"."task_id" = "task_assignment_tbl"."task_id") AND ("t"."assigned_by" = "auth"."uid"())))) OR (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 1))))));



CREATE POLICY "task_attachment_manager_insert" ON "public"."task_attachment_tbl" FOR INSERT TO "authenticated" WITH CHECK ((("uploaded_by" = "auth"."uid"()) AND (EXISTS ( SELECT 1
   FROM "public"."task_tbl" "t"
  WHERE (("t"."task_id" = "task_attachment_tbl"."task_id") AND (("t"."assigned_by" = "auth"."uid"()) OR ("t"."created_by" = "auth"."uid"())))))));



CREATE POLICY "task_attachment_select" ON "public"."task_attachment_tbl" FOR SELECT TO "authenticated" USING ((("uploaded_by" = "auth"."uid"()) OR (EXISTS ( SELECT 1
   FROM "public"."task_assignment_tbl" "ta"
  WHERE (("ta"."task_id" = "task_attachment_tbl"."task_id") AND ("ta"."employee_id" = "auth"."uid"())))) OR (EXISTS ( SELECT 1
   FROM "public"."task_tbl" "t"
  WHERE (("t"."task_id" = "task_attachment_tbl"."task_id") AND ("t"."assigned_employee_id" = "auth"."uid"())))) OR (EXISTS ( SELECT 1
   FROM "public"."user_tbl" "u"
  WHERE (("u"."user_id" = "auth"."uid"()) AND ("u"."role_id" = 1))))));



ALTER TABLE "public"."task_attachment_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."task_category_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "task_chat_insert" ON "public"."task_chat_message_tbl" FOR INSERT TO "authenticated" WITH CHECK ((("sender_id" = "auth"."uid"()) AND "public"."aepm_is_task_member"("task_id", "auth"."uid"())));



ALTER TABLE "public"."task_chat_message_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "task_chat_select" ON "public"."task_chat_message_tbl" FOR SELECT TO "authenticated" USING ("public"."aepm_is_task_member"("task_id", "auth"."uid"()));



ALTER TABLE "public"."task_dependency_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."task_escalation_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."task_progress_evidence_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."task_progress_submission_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."task_progress_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."task_progress_verification_config_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."task_tbl" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."user_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "working_hours_select_authenticated" ON "public"."working_hours_tbl" FOR SELECT TO "authenticated" USING (true);



ALTER TABLE "public"."working_hours_tbl" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "working_hours_update_admin" ON "public"."working_hours_tbl" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."user_tbl"
  WHERE (("user_tbl"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("user_tbl"."role_id" = 1) AND (("user_tbl"."account_status")::"text" = 'Active'::"text"))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."user_tbl"
  WHERE (("user_tbl"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("user_tbl"."role_id" = 1) AND (("user_tbl"."account_status")::"text" = 'Active'::"text")))));





ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";





GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."clean_text"("p_value" "text", "p_max" integer, "p_required" boolean) FROM PUBLIC;



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."has_role"("p_role" bigint) FROM PUBLIC;



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."investigation_json"("p_investigation_id" bigint) FROM PUBLIC;



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."message_json"("p_message_id" bigint) FROM PUBLIC;



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."reference_id"("p_reference" "text") FROM PUBLIC;



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."report_json"("p_report_id" "uuid") FROM PUBLIC;



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."require_role"("p_role" bigint) FROM PUBLIC;



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."send_message"("p_report_id" "uuid", "p_sender" "text", "p_content" "text") FROM PUBLIC;



REVOKE ALL ON FUNCTION "aepm_anonymous_private"."touch_updated_at"() FROM PUBLIC;











































































































































































GRANT ALL ON FUNCTION "public"."aepm_add_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_add_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_add_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_admin_report_messages"("p_report_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_admin_report_messages"("p_report_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_admin_report_messages"("p_report_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_anonymous_current_role_id"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_anonymous_current_role_id"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_anonymous_investigation_history"("p_report_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_anonymous_investigation_history"("p_report_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_anonymous_investigation_history"("p_report_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_anonymous_reference_hash"("p_reference" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_anonymous_reference_hash"("p_reference" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_anonymous_require_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_anonymous_require_admin"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_anonymous_require_employee"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_anonymous_require_employee"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_anonymous_set_updated_at"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_anonymous_set_updated_at"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_anonymous_valid_transition"("p_old_status" "text", "p_new_status" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_anonymous_valid_transition"("p_old_status" "text", "p_new_status" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_auto_generate_daily_qr"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_auto_generate_daily_qr"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_can_read_team_escalation"("p_task_id" "uuid", "p_employee_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_can_read_team_escalation"("p_task_id" "uuid", "p_employee_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_can_read_team_escalation"("p_task_id" "uuid", "p_employee_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_can_view_attendance"("p_employee_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_can_view_attendance"("p_employee_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_can_view_attendance"("p_employee_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_can_view_attendance"("p_employee_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_chat_can_access_message"("p_message_id" "uuid", "p_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_chat_can_access_message"("p_message_id" "uuid", "p_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_chat_can_access_message"("p_message_id" "uuid", "p_user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_chat_can_upload_for_message"("p_message_id" "uuid", "p_conversation_id" "uuid", "p_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_chat_can_upload_for_message"("p_message_id" "uuid", "p_conversation_id" "uuid", "p_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_chat_can_upload_for_message"("p_message_id" "uuid", "p_conversation_id" "uuid", "p_user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_chat_is_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_chat_is_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_chat_is_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_chat_storage_conversation_id"("p_object_name" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_chat_storage_conversation_id"("p_object_name" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_chat_storage_conversation_id"("p_object_name" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_chat_storage_message_id"("p_object_name" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_chat_storage_message_id"("p_object_name" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_chat_storage_message_id"("p_object_name" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_chat_storage_user_id"("p_object_name" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_chat_storage_user_id"("p_object_name" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_chat_storage_user_id"("p_object_name" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_checkout_attendance"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_checkout_attendance"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_checkout_attendance"() TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_create_team_chat"("p_team_name" "text", "p_member_ids" "uuid"[]) TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_create_team_chat"("p_team_name" "text", "p_member_ids" "uuid"[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_create_team_chat"("p_team_name" "text", "p_member_ids" "uuid"[]) TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_current_role_id"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_current_role_id"() TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_current_role_id"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_current_role_id"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_daily_task_before_update"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_daily_task_before_update"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_employee_report_messages"("p_reference_number" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_employee_report_messages"("p_reference_number" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_employee_report_messages"("p_reference_number" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_generate_daily_qr"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_generate_daily_qr"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_generate_daily_qr"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_get_anonymous_investigation"("p_report_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_get_anonymous_investigation"("p_report_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_get_anonymous_investigation"("p_report_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_get_anonymous_report"("p_report_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_get_anonymous_report"("p_report_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_get_anonymous_report"("p_report_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_get_available_chat_users"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_get_available_chat_users"() TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_get_available_chat_users"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_get_available_chat_users"() TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_get_available_team_chat_users"() TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_get_available_team_chat_users"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_get_available_team_chat_users"() TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_get_or_create_private_chat"("p_other_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_get_or_create_private_chat"("p_other_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_get_or_create_private_chat"("p_other_user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_init_assignment_deadline"() TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_init_assignment_deadline"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_init_assignment_deadline"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_is_current_task_member"("p_task_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_is_current_task_member"("p_task_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_is_current_task_member"("p_task_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_is_task_member"("p_task_id" "uuid", "p_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_is_task_member"("p_task_id" "uuid", "p_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_is_task_member"("p_task_id" "uuid", "p_user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_leave_team_chat"("p_conversation_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_leave_team_chat"("p_conversation_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_leave_team_chat"("p_conversation_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_list_anonymous_reports"("p_status" "text", "p_category" "text", "p_start_date" "date", "p_end_date" "date", "p_limit" integer, "p_offset" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_list_anonymous_reports"("p_status" "text", "p_category" "text", "p_start_date" "date", "p_end_date" "date", "p_limit" integer, "p_offset" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_list_anonymous_reports"("p_status" "text", "p_category" "text", "p_start_date" "date", "p_end_date" "date", "p_limit" integer, "p_offset" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_manager_approve_progress_submission"("p_submission_id" "uuid", "p_review_comment" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_manager_approve_progress_submission"("p_submission_id" "uuid", "p_review_comment" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_manager_approve_progress_submission"("p_submission_id" "uuid", "p_review_comment" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_mark_chat_read"("p_conversation_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_mark_chat_read"("p_conversation_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_mark_chat_read"("p_conversation_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_member_deadline_rows"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_member_deadline_rows"() TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_notify_employee_progress_result"() TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_notify_employee_progress_result"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_notify_employee_progress_result"() TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_notify_manager_progress_resubmission"() TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_notify_manager_progress_resubmission"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_notify_manager_progress_resubmission"() TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_notify_manager_progress_submission"() TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_notify_manager_progress_submission"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_notify_manager_progress_submission"() TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_recalculate_team_task_progress"("p_task_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_recalculate_team_task_progress"("p_task_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_recalculate_team_task_progress"("p_task_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_remove_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_remove_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_remove_team_member"("p_conversation_id" "uuid", "p_user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_rename_team_chat"("p_conversation_id" "uuid", "p_team_name" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_rename_team_chat"("p_conversation_id" "uuid", "p_team_name" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_rename_team_chat"("p_conversation_id" "uuid", "p_team_name" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_resubmit_progress_revision"("p_submission_id" "uuid", "p_proposed_progress" numeric, "p_progress_note" "text", "p_verification_deadline" timestamp with time zone) TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_resubmit_progress_revision"("p_submission_id" "uuid", "p_proposed_progress" numeric, "p_progress_note" "text", "p_verification_deadline" timestamp with time zone) TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_resubmit_progress_revision"("p_submission_id" "uuid", "p_proposed_progress" numeric, "p_progress_note" "text", "p_verification_deadline" timestamp with time zone) TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_save_anonymous_investigation"("p_report_id" "uuid", "p_investigation_note" "text", "p_new_status" "text", "p_resolution" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_save_anonymous_investigation"("p_report_id" "uuid", "p_investigation_note" "text", "p_new_status" "text", "p_resolution" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_save_anonymous_investigation"("p_report_id" "uuid", "p_investigation_note" "text", "p_new_status" "text", "p_resolution" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_save_chat_attachment"("p_message_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_save_chat_attachment"("p_message_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_save_chat_attachment"("p_message_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_save_progress_evidence"("p_submission_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_save_progress_evidence"("p_submission_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_save_progress_evidence"("p_submission_id" "uuid", "p_file_name" "text", "p_file_path" "text", "p_file_type" "text", "p_file_size" bigint) TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_scan_attendance"("p_qr_token" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_scan_attendance"("p_qr_token" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_scan_attendance"("p_qr_token" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_send_admin_report_message"("p_report_id" "uuid", "p_message_text" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_send_admin_report_message"("p_report_id" "uuid", "p_message_text" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_send_admin_report_message"("p_report_id" "uuid", "p_message_text" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_send_chat_message"("p_conversation_id" "uuid", "p_message_text" "text", "p_message_type" character varying) TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_send_chat_message"("p_conversation_id" "uuid", "p_message_text" "text", "p_message_type" character varying) TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_send_chat_message"("p_conversation_id" "uuid", "p_message_text" "text", "p_message_type" character varying) TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_send_employee_report_message"("p_reference_number" "text", "p_message_text" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_send_employee_report_message"("p_reference_number" "text", "p_message_text" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_send_employee_report_message"("p_reference_number" "text", "p_message_text" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_set_my_team_task_status"("p_task_id" "uuid", "p_status" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_set_my_team_task_status"("p_task_id" "uuid", "p_status" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_set_my_team_task_status"("p_task_id" "uuid", "p_status" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_submit_anonymous_report"("p_report_category" "text", "p_subject" "text", "p_report_description" "text", "p_evidence_file" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_submit_anonymous_report"("p_report_category" "text", "p_subject" "text", "p_report_description" "text", "p_evidence_file" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_submit_anonymous_report"("p_report_category" "text", "p_subject" "text", "p_report_description" "text", "p_evidence_file" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."aepm_track_anonymous_report"("p_reference_number" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."aepm_track_anonymous_report"("p_reference_number" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_track_anonymous_report"("p_reference_number" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."aepm_update_task_assignment_progress"("p_task_id" "uuid", "p_employee_id" "uuid", "p_progress" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."aepm_update_task_assignment_progress"("p_task_id" "uuid", "p_employee_id" "uuid", "p_progress" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."aepm_update_task_assignment_progress"("p_task_id" "uuid", "p_employee_id" "uuid", "p_progress" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."calculate_attendance_kpi"("p_employee_id" "uuid", "p_start" "date", "p_end" "date") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."calculate_attendance_kpi"("p_employee_id" "uuid", "p_start" "date", "p_end" "date") TO "authenticated";
GRANT ALL ON FUNCTION "public"."calculate_attendance_kpi"("p_employee_id" "uuid", "p_start" "date", "p_end" "date") TO "service_role";



REVOKE ALL ON FUNCTION "public"."can_manage_notification_settings"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."can_manage_notification_settings"() TO "service_role";
GRANT ALL ON FUNCTION "public"."can_manage_notification_settings"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."can_read_system_announcement"("p_announcement_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."can_read_system_announcement"("p_announcement_id" "uuid") TO "service_role";
GRANT ALL ON FUNCTION "public"."can_read_system_announcement"("p_announcement_id" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."cancel_scheduled_announcement"("p_schedule_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cancel_scheduled_announcement"("p_schedule_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cancel_scheduled_announcement"("p_schedule_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_notification_once"("p_recipient_id" "uuid", "p_title" "text", "p_message" "text", "p_type" "text", "p_task_id" "uuid", "p_escalation_id" bigint, "p_event_key" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_notification_once"("p_recipient_id" "uuid", "p_title" "text", "p_message" "text", "p_type" "text", "p_task_id" "uuid", "p_escalation_id" bigint, "p_event_key" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."create_notification_once"("p_recipient_id" "uuid", "p_title" "text", "p_message" "text", "p_type" "text", "p_task_id" "uuid", "p_escalation_id" bigint, "p_event_key" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_notification_once"("p_recipient_id" "uuid", "p_title" "text", "p_message" "text", "p_type" "text", "p_task_id" "uuid", "p_escalation_id" bigint, "p_event_key" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."get_announcement_recipients"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_announcement_recipients"() TO "service_role";
GRANT ALL ON FUNCTION "public"."get_announcement_recipients"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."get_manager_performance_reports"("p_employee_id" "uuid", "p_department" "text", "p_period_start" "date", "p_period_end" "date", "p_limit" integer, "p_offset" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_manager_performance_reports"("p_employee_id" "uuid", "p_department" "text", "p_period_start" "date", "p_period_end" "date", "p_limit" integer, "p_offset" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_manager_performance_reports"("p_employee_id" "uuid", "p_department" "text", "p_period_start" "date", "p_period_end" "date", "p_limit" integer, "p_offset" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."get_manager_report_options"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_manager_report_options"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_manager_report_options"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."get_scheduled_announcement_detail"("p_schedule_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_scheduled_announcement_detail"("p_schedule_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_scheduled_announcement_detail"("p_schedule_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."get_system_announcement_detail"("p_announcement_id" "uuid", "p_notification_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_system_announcement_detail"("p_announcement_id" "uuid", "p_notification_id" "uuid") TO "service_role";
GRANT ALL ON FUNCTION "public"."get_system_announcement_detail"("p_announcement_id" "uuid", "p_notification_id" "uuid") TO "authenticated";



GRANT ALL ON FUNCTION "public"."handle_completed_prerequisite_task"() TO "anon";
GRANT ALL ON FUNCTION "public"."handle_completed_prerequisite_task"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."handle_completed_prerequisite_task"() TO "service_role";



GRANT ALL ON FUNCTION "public"."handle_dependency_rule_change"() TO "anon";
GRANT ALL ON FUNCTION "public"."handle_dependency_rule_change"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."handle_dependency_rule_change"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."is_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_admin"() TO "anon";
GRANT ALL ON FUNCTION "public"."is_admin"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_admin"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."is_manager"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_manager"() TO "anon";
GRANT ALL ON FUNCTION "public"."is_manager"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_manager"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."list_announcement_recipients"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."list_announcement_recipients"() TO "service_role";
GRANT ALL ON FUNCTION "public"."list_announcement_recipients"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."manager_handle_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."manager_handle_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") TO "service_role";
GRANT ALL ON FUNCTION "public"."manager_handle_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."manager_handle_level2_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."manager_handle_level2_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."manager_handle_level2_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."manager_handle_level2_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."manager_handle_level3_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."manager_handle_level3_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."manager_handle_level3_escalation"("p_escalation_id" bigint, "p_action" "text", "p_note" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."notify_holiday_changes"() TO "anon";
GRANT ALL ON FUNCTION "public"."notify_holiday_changes"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."notify_holiday_changes"() TO "service_role";



GRANT ALL ON FUNCTION "public"."notify_task_cancelled"() TO "anon";
GRANT ALL ON FUNCTION "public"."notify_task_cancelled"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."notify_task_cancelled"() TO "service_role";



GRANT ALL ON FUNCTION "public"."notify_working_hours_changes"() TO "anon";
GRANT ALL ON FUNCTION "public"."notify_working_hours_changes"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."notify_working_hours_changes"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."process_aepm_deadlines"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."process_scheduled_announcements"() FROM PUBLIC;



GRANT ALL ON FUNCTION "public"."refresh_task_dependency_status"("p_task_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."refresh_task_dependency_status"("p_task_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."refresh_task_dependency_status"("p_task_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."reschedule_system_announcement"("p_schedule_id" "uuid", "p_scheduled_at" timestamp with time zone, "p_expected_updated_at" timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."reschedule_system_announcement"("p_schedule_id" "uuid", "p_scheduled_at" timestamp with time zone, "p_expected_updated_at" timestamp with time zone) TO "authenticated";
GRANT ALL ON FUNCTION "public"."reschedule_system_announcement"("p_schedule_id" "uuid", "p_scheduled_at" timestamp with time zone, "p_expected_updated_at" timestamp with time zone) TO "service_role";



REVOKE ALL ON FUNCTION "public"."run_aepm_automation"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."run_notification_reminder_rules"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."run_notification_reminder_rules"() TO "service_role";
GRANT ALL ON FUNCTION "public"."run_notification_reminder_rules"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."schedule_system_announcement"("p_schedule_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_scheduled_at" timestamp with time zone, "p_attachments" "jsonb", "p_links" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."schedule_system_announcement"("p_schedule_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_scheduled_at" timestamp with time zone, "p_attachments" "jsonb", "p_links" "jsonb") TO "authenticated";
GRANT ALL ON FUNCTION "public"."schedule_system_announcement"("p_schedule_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_scheduled_at" timestamp with time zone, "p_attachments" "jsonb", "p_links" "jsonb") TO "service_role";



REVOKE ALL ON FUNCTION "public"."send_system_announcement"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[]) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."send_system_announcement"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[]) TO "service_role";
GRANT ALL ON FUNCTION "public"."send_system_announcement"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[]) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."send_system_announcement_v2"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_attachments" "jsonb", "p_links" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."send_system_announcement_v2"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_attachments" "jsonb", "p_links" "jsonb") TO "service_role";
GRANT ALL ON FUNCTION "public"."send_system_announcement_v2"("p_announcement_id" "uuid", "p_subject" "text", "p_message" "text", "p_audience" "text", "p_recipient_ids" "uuid"[], "p_attachments" "jsonb", "p_links" "jsonb") TO "authenticated";



GRANT ALL ON TABLE "public"."performance_feedback_tbl" TO "anon";
GRANT ALL ON TABLE "public"."performance_feedback_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."performance_feedback_tbl" TO "service_role";



REVOKE ALL ON FUNCTION "public"."update_own_performance_feedback"("p_feedback_id" bigint, "p_original_text" "text", "p_new_text" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."update_own_performance_feedback"("p_feedback_id" bigint, "p_original_text" "text", "p_new_text" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_own_performance_feedback"("p_feedback_id" bigint, "p_original_text" "text", "p_new_text" "text") TO "service_role";
























GRANT ALL ON TABLE "public"."aepm_deadline_state_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."ai_config_tbl" TO "anon";
GRANT ALL ON TABLE "public"."ai_config_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."ai_config_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."ai_config_tbl_ai_config_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."ai_config_tbl_ai_config_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."ai_config_tbl_ai_config_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."ai_performance_snapshot_tbl" TO "anon";
GRANT ALL ON TABLE "public"."ai_performance_snapshot_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."ai_performance_snapshot_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."ai_recommendation_tbl" TO "anon";
GRANT ALL ON TABLE "public"."ai_recommendation_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."ai_recommendation_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."announcement_attachment_tbl" TO "service_role";
GRANT SELECT ON TABLE "public"."announcement_attachment_tbl" TO "authenticated";



GRANT ALL ON TABLE "public"."announcement_link_tbl" TO "service_role";
GRANT SELECT ON TABLE "public"."announcement_link_tbl" TO "authenticated";



GRANT ALL ON TABLE "public"."anonymous_message_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."anonymous_message_tbl_message_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."anonymous_report_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."attendance_qr_code_tbl" TO "anon";
GRANT ALL ON TABLE "public"."attendance_qr_code_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."attendance_qr_code_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."attendance_record_tbl" TO "anon";
GRANT ALL ON TABLE "public"."attendance_record_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."attendance_record_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."attendance_record_tbl_attendance_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."attendance_record_tbl_attendance_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."attendance_record_tbl_attendance_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."chat_attachment_tbl" TO "anon";
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."chat_attachment_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."chat_attachment_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."chat_conversation_tbl" TO "anon";
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."chat_conversation_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."chat_conversation_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."chat_member_tbl" TO "anon";
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."chat_member_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."chat_member_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."chat_message_tbl" TO "anon";
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."chat_message_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."chat_message_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."deadline_config" TO "authenticated";
GRANT ALL ON TABLE "public"."deadline_config" TO "service_role";



GRANT ALL ON TABLE "public"."employee_daily_task_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."employee_daily_task_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."escalation_rule_tbl" TO "anon";
GRANT ALL ON TABLE "public"."escalation_rule_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."escalation_rule_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."escalation_rule_tbl_rule_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."escalation_rule_tbl_rule_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."escalation_rule_tbl_rule_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."extension_request_tbl" TO "anon";
GRANT ALL ON TABLE "public"."extension_request_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."extension_request_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."extension_request_tbl_request_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."extension_request_tbl_request_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."extension_request_tbl_request_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."holiday_tbl" TO "anon";
GRANT ALL ON TABLE "public"."holiday_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."holiday_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."holiday_tbl_holiday_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."holiday_tbl_holiday_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."holiday_tbl_holiday_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."investigation_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."investigation_tbl_investigation_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."kpi_component_tbl" TO "anon";
GRANT ALL ON TABLE "public"."kpi_component_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."kpi_component_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."kpi_component_tbl_component_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."kpi_component_tbl_component_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."kpi_component_tbl_component_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."kpi_config_tbl" TO "anon";
GRANT ALL ON TABLE "public"."kpi_config_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."kpi_config_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."kpi_config_tbl_config_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."kpi_config_tbl_config_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."kpi_config_tbl_config_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."kpi_result_tbl" TO "anon";
GRANT ALL ON TABLE "public"."kpi_result_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."kpi_result_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."kpi_result_tbl_result_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."kpi_result_tbl_result_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."kpi_result_tbl_result_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."notification_rule_tbl" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."notification_rule_tbl" TO "authenticated";



GRANT ALL ON SEQUENCE "public"."notification_rule_tbl_notification_rule_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."notification_rule_tbl_notification_rule_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."notification_rule_tbl_notification_rule_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."notification_tbl" TO "anon";
GRANT ALL ON TABLE "public"."notification_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."notification_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."notification_template_tbl" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."notification_template_tbl" TO "authenticated";



GRANT ALL ON SEQUENCE "public"."notification_template_tbl_template_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."notification_template_tbl_template_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."notification_template_tbl_template_id_seq" TO "service_role";



GRANT ALL ON SEQUENCE "public"."performance_feedback_tbl_feedback_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."performance_feedback_tbl_feedback_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."performance_feedback_tbl_feedback_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."performance_report_tbl" TO "anon";
GRANT ALL ON TABLE "public"."performance_report_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."performance_report_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."performance_report_tbl_report_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."performance_report_tbl_report_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."performance_report_tbl_report_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."task_escalation_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_escalation_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_escalation_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."task_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."user_tbl" TO "anon";
GRANT ALL ON TABLE "public"."user_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."user_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."performance_risk_history_v" TO "anon";
GRANT ALL ON TABLE "public"."performance_risk_history_v" TO "authenticated";
GRANT ALL ON TABLE "public"."performance_risk_history_v" TO "service_role";



GRANT ALL ON TABLE "public"."role_tbl" TO "anon";
GRANT ALL ON TABLE "public"."role_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."role_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."role_tbl_role_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."role_tbl_role_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."role_tbl_role_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."scheduled_announcement_tbl" TO "service_role";
GRANT SELECT ON TABLE "public"."scheduled_announcement_tbl" TO "authenticated";



GRANT ALL ON TABLE "public"."system_announcement_tbl" TO "service_role";
GRANT SELECT ON TABLE "public"."system_announcement_tbl" TO "authenticated";



GRANT ALL ON TABLE "public"."system_config_tbl" TO "anon";
GRANT ALL ON TABLE "public"."system_config_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."system_config_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."system_config_tbl_config_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."system_config_tbl_config_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."system_config_tbl_config_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."task_assignment_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_assignment_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_assignment_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."task_attachment_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_attachment_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_attachment_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."task_category_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_category_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_category_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."task_category_tbl_category_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."task_category_tbl_category_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."task_category_tbl_category_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."task_chat_message_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_chat_message_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_chat_message_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."task_dependency_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_dependency_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_dependency_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."task_dependency_tbl_dependency_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."task_dependency_tbl_dependency_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."task_dependency_tbl_dependency_id_seq" TO "service_role";



GRANT ALL ON SEQUENCE "public"."task_escalation_tbl_escalation_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."task_escalation_tbl_escalation_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."task_escalation_tbl_escalation_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."task_progress_evidence_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_progress_evidence_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_progress_evidence_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."task_progress_submission_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_progress_submission_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_progress_submission_tbl" TO "service_role";



GRANT ALL ON TABLE "public"."task_progress_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_progress_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_progress_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."task_progress_tbl_progress_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."task_progress_tbl_progress_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."task_progress_tbl_progress_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."task_progress_verification_config_tbl" TO "anon";
GRANT ALL ON TABLE "public"."task_progress_verification_config_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."task_progress_verification_config_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."task_progress_verification_config_tbl_config_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."task_progress_verification_config_tbl_config_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."task_progress_verification_config_tbl_config_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."working_hours_tbl" TO "anon";
GRANT ALL ON TABLE "public"."working_hours_tbl" TO "authenticated";
GRANT ALL ON TABLE "public"."working_hours_tbl" TO "service_role";



GRANT ALL ON SEQUENCE "public"."working_hours_tbl_working_hours_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."working_hours_tbl_working_hours_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."working_hours_tbl_working_hours_id_seq" TO "service_role";









ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";































