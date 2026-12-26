CREATE TYPE public.app_role AS ENUM ('student','teacher');
CREATE TABLE public.user_roles(user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,role public.app_role NOT NULL);
GRANT SELECT ON public.user_roles TO authenticated; GRANT ALL ON public.user_roles TO service_role; ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
CREATE POLICY role_self ON public.user_roles FOR SELECT TO authenticated USING(user_id=(select auth.uid()));
CREATE FUNCTION public.has_role(_user_id uuid,_role public.app_role) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND role=_role) $$;
REVOKE ALL ON FUNCTION public.has_role(uuid,public.app_role) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.has_role(uuid,public.app_role) TO authenticated,service_role;
CREATE TABLE public.classes(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),teacher_id uuid NOT NULL,name text NOT NULL,join_code text NOT NULL UNIQUE DEFAULT upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX classes_teacher_idx ON public.classes(teacher_id,created_at DESC);
GRANT SELECT ON public.classes TO authenticated; GRANT ALL ON public.classes TO service_role; ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
CREATE TABLE public.class_members(class_id uuid NOT NULL REFERENCES public.classes(id),student_id uuid NOT NULL,joined_at timestamptz NOT NULL DEFAULT now(),PRIMARY KEY(class_id,student_id));
CREATE INDEX members_student_idx ON public.class_members(student_id,class_id);
GRANT SELECT ON public.class_members TO authenticated; GRANT ALL ON public.class_members TO service_role; ALTER TABLE public.class_members ENABLE ROW LEVEL SECURITY;
CREATE POLICY classes_read ON public.classes FOR SELECT TO authenticated USING(teacher_id=(select auth.uid()) OR id IN(SELECT class_id FROM public.class_members WHERE student_id=(select auth.uid())));
CREATE POLICY members_read ON public.class_members FOR SELECT TO authenticated USING(student_id=(select auth.uid()) OR class_id IN(SELECT id FROM public.classes WHERE teacher_id=(select auth.uid())));
CREATE TABLE public.sessions(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),class_id uuid NOT NULL REFERENCES public.classes(id),title text NOT NULL,opened_at timestamptz NOT NULL DEFAULT now(),late_at timestamptz NOT NULL,code_expires_at timestamptz NOT NULL,closed_at timestamptz);
CREATE INDEX sessions_class_idx ON public.sessions(class_id,opened_at DESC);
CREATE UNIQUE INDEX one_open_session ON public.sessions(class_id) WHERE closed_at IS NULL;
GRANT SELECT ON public.sessions TO authenticated; GRANT ALL ON public.sessions TO service_role; ALTER TABLE public.sessions ENABLE ROW LEVEL SECURITY;
CREATE POLICY sessions_read ON public.sessions FOR SELECT TO authenticated USING(class_id IN(SELECT id FROM public.classes));
CREATE TABLE public.session_codes(session_id uuid PRIMARY KEY REFERENCES public.sessions(id),code text NOT NULL UNIQUE);
GRANT ALL ON public.session_codes TO service_role; ALTER TABLE public.session_codes ENABLE ROW LEVEL SECURITY;
CREATE TABLE public.attendance(session_id uuid NOT NULL REFERENCES public.sessions(id),student_id uuid NOT NULL,status text NOT NULL DEFAULT 'pending',checked_in_at timestamptz,checked_out_at timestamptz,verification_method text,PRIMARY KEY(session_id,student_id));
CREATE INDEX attendance_student_idx ON public.attendance(student_id,session_id);
GRANT SELECT ON public.attendance TO authenticated; GRANT ALL ON public.attendance TO service_role; ALTER TABLE public.attendance ENABLE ROW LEVEL SECURITY;
CREATE POLICY attendance_read ON public.attendance FOR SELECT TO authenticated USING(student_id=(select auth.uid()) OR session_id IN(SELECT s.id FROM public.sessions s JOIN public.classes c ON c.id=s.class_id WHERE c.teacher_id=(select auth.uid())));
CREATE TABLE public.attendance_audits(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),session_id uuid NOT NULL REFERENCES public.sessions(id),student_id uuid NOT NULL,teacher_id uuid NOT NULL,old_status text NOT NULL,new_status text NOT NULL,reason text NOT NULL,created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX audits_session_idx ON public.attendance_audits(session_id,created_at DESC); CREATE INDEX audits_student_idx ON public.attendance_audits(student_id); CREATE INDEX audits_teacher_idx ON public.attendance_audits(teacher_id);
GRANT SELECT ON public.attendance_audits TO authenticated; GRANT ALL ON public.attendance_audits TO service_role; ALTER TABLE public.attendance_audits ENABLE ROW LEVEL SECURITY;
CREATE POLICY audits_read ON public.attendance_audits FOR SELECT TO authenticated USING(teacher_id=(select auth.uid()) OR student_id=(select auth.uid()));
CREATE TABLE public.passkeys(id text PRIMARY KEY,user_id uuid NOT NULL,public_key text NOT NULL,counter bigint NOT NULL DEFAULT 0,transports jsonb NOT NULL DEFAULT '[]',created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX passkeys_user_idx ON public.passkeys(user_id); GRANT ALL ON public.passkeys TO service_role; ALTER TABLE public.passkeys ENABLE ROW LEVEL SECURITY;
CREATE TABLE public.passkey_challenges(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),user_id uuid NOT NULL,challenge text NOT NULL,origin text NOT NULL,rp_id text NOT NULL,session_id uuid REFERENCES public.sessions(id),action text NOT NULL,expires_at timestamptz NOT NULL DEFAULT now()+interval '3 minutes',consumed_at timestamptz);
CREATE INDEX challenges_user_idx ON public.passkey_challenges(user_id,expires_at); CREATE INDEX challenges_session_idx ON public.passkey_challenges(session_id); GRANT ALL ON public.passkey_challenges TO service_role; ALTER TABLE public.passkey_challenges ENABLE ROW LEVEL SECURITY;
CREATE FUNCTION public.record_attendance(p_user uuid,p_session uuid,p_action text,p_method text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s public.sessions; a public.attendance; t timestamptz:=clock_timestamp();
BEGIN
 SELECT * INTO s FROM public.sessions WHERE id=p_session FOR UPDATE;
 IF s.id IS NULL OR s.closed_at IS NOT NULL OR t>=s.code_expires_at THEN RAISE EXCEPTION 'Session is closed or its attendance code has expired.'; END IF;
 IF NOT public.has_role(p_user,'student') THEN RAISE EXCEPTION 'Only student accounts can take attendance.'; END IF;
 SELECT * INTO a FROM public.attendance WHERE session_id=p_session AND student_id=p_user FOR UPDATE;
 IF a.session_id IS NULL THEN RAISE EXCEPTION 'Join this class before the session opens.'; END IF;
 IF p_action='in' THEN
  IF a.checked_in_at IS NOT NULL OR a.status<>'pending' THEN RAISE EXCEPTION 'You have already checked in or your attendance was manually corrected.'; END IF;
  UPDATE public.attendance SET checked_in_at=t,status=CASE WHEN t>s.late_at THEN 'late' ELSE 'present' END,verification_method=p_method WHERE session_id=p_session AND student_id=p_user RETURNING * INTO a;
 ELSIF p_action='out' THEN
  IF a.checked_in_at IS NULL THEN RAISE EXCEPTION 'Check in before checking out.'; END IF;
  IF a.checked_out_at IS NOT NULL THEN RAISE EXCEPTION 'You have already checked out.'; END IF;
  UPDATE public.attendance SET checked_out_at=t,verification_method=p_method WHERE session_id=p_session AND student_id=p_user RETURNING * INTO a;
 ELSE RAISE EXCEPTION 'Invalid attendance action.'; END IF;
 RETURN to_jsonb(a);
END $$;
REVOKE ALL ON FUNCTION public.record_attendance(uuid,uuid,text,text) FROM PUBLIC,anon,authenticated; GRANT EXECUTE ON FUNCTION public.record_attendance(uuid,uuid,text,text) TO service_role;
CREATE FUNCTION public.rollcall_command(p_command text,p_data jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r public.app_role; c public.classes; s public.sessions; a public.attendance; new_id uuid; mins int; expiry int; result jsonb;
BEGIN
 IF u IS NULL THEN RAISE EXCEPTION 'Sign in to continue.'; END IF;
 SELECT role INTO r FROM public.user_roles WHERE user_id=u;
 IF p_command='onboard' THEN
  IF r IS NOT NULL THEN RETURN jsonb_build_object('role',r); END IF;
  IF p_data->>'role' NOT IN('student','teacher') THEN RAISE EXCEPTION 'Choose student or teacher.'; END IF;
  INSERT INTO public.user_roles(user_id,role) VALUES(u,(p_data->>'role')::public.app_role) ON CONFLICT DO NOTHING;
  RETURN jsonb_build_object('role',p_data->>'role');
 END IF;
 IF r IS NULL THEN RAISE EXCEPTION 'Choose your account role first.'; END IF;
 IF p_command='create_class' THEN
  IF r<>'teacher' THEN RAISE EXCEPTION 'A teacher account is required.'; END IF;
  IF length(trim(p_data->>'name')) NOT BETWEEN 1 AND 80 THEN RAISE EXCEPTION 'Class name must contain 1–80 characters.'; END IF;
  INSERT INTO public.classes(teacher_id,name) VALUES(u,trim(p_data->>'name')) RETURNING * INTO c; RETURN to_jsonb(c);
 ELSIF p_command='join_class' THEN
  IF r<>'student' THEN RAISE EXCEPTION 'A student account is required.'; END IF;
  SELECT * INTO c FROM public.classes WHERE join_code=upper(trim(p_data->>'code'));
  IF c.id IS NULL THEN RAISE EXCEPTION 'Class join code not found.'; END IF;
  INSERT INTO public.class_members(class_id,student_id) VALUES(c.id,u) ON CONFLICT DO NOTHING;
  RETURN jsonb_build_object('class_id',c.id,'name',c.name);
 ELSIF p_command='attend' THEN
  SELECT s1.* INTO s FROM public.sessions s1 JOIN public.session_codes sc ON sc.session_id=s1.id WHERE sc.code=upper(p_data->>'code');
  IF s.id IS NULL THEN RAISE EXCEPTION 'Session code not found.'; END IF;
  RETURN public.record_attendance(u,s.id,p_data->>'action','account');
 END IF;
 IF r<>'teacher' THEN RAISE EXCEPTION 'A teacher account is required.'; END IF;
 IF p_command='open_session' THEN
  SELECT * INTO c FROM public.classes WHERE id=(p_data->>'class_id')::uuid AND teacher_id=u FOR UPDATE;
  IF c.id IS NULL THEN RAISE EXCEPTION 'Class not found or not yours.'; END IF;
  mins:=(p_data->>'late_minutes')::int; expiry:=(p_data->>'expiry_minutes')::int;
  IF mins NOT BETWEEN 0 AND 120 OR expiry NOT BETWEEN 1 AND 240 OR mins>expiry THEN RAISE EXCEPTION 'Invalid cutoff or expiry.'; END IF;
  IF length(trim(p_data->>'title')) NOT BETWEEN 1 AND 80 THEN RAISE EXCEPTION 'Session title must contain 1–80 characters.'; END IF;
  INSERT INTO public.sessions(class_id,title,late_at,code_expires_at) VALUES(c.id,trim(p_data->>'title'),now()+make_interval(mins=>mins),now()+make_interval(mins=>expiry)) RETURNING * INTO s;
  INSERT INTO public.session_codes(session_id,code) VALUES(s.id,upper(substr(replace(gen_random_uuid()::text,'-',''),1,6)));
  INSERT INTO public.attendance(session_id,student_id) SELECT s.id,student_id FROM public.class_members WHERE class_id=c.id;
  RETURN to_jsonb(s);
 END IF;
 SELECT s1.* INTO s FROM public.sessions s1 JOIN public.classes c1 ON c1.id=s1.class_id WHERE s1.id=(p_data->>'session_id')::uuid AND c1.teacher_id=u FOR UPDATE OF s1;
 IF s.id IS NULL THEN RAISE EXCEPTION 'Session not found or not yours.'; END IF;
 IF p_command='close_session' THEN
  IF s.closed_at IS NOT NULL THEN RAISE EXCEPTION 'Session is already closed.'; END IF;
  UPDATE public.sessions SET closed_at=clock_timestamp() WHERE id=s.id;
  UPDATE public.attendance SET status='absent' WHERE session_id=s.id AND status='pending';
  RETURN jsonb_build_object('closed',true);
 ELSIF p_command='correct' THEN
  IF p_data->>'status' NOT IN('present','late','absent') OR length(trim(p_data->>'reason')) NOT BETWEEN 3 AND 500 THEN RAISE EXCEPTION 'Choose a status and give a reason of 3–500 characters.'; END IF;
  SELECT * INTO a FROM public.attendance WHERE session_id=s.id AND student_id=(p_data->>'student_id')::uuid FOR UPDATE;
  IF a.session_id IS NULL THEN RAISE EXCEPTION 'Student is not in this session roster.'; END IF;
  INSERT INTO public.attendance_audits(session_id,student_id,teacher_id,old_status,new_status,reason) VALUES(s.id,a.student_id,u,a.status,p_data->>'status',trim(p_data->>'reason'));
  UPDATE public.attendance SET status=p_data->>'status' WHERE session_id=s.id AND student_id=a.student_id;
  RETURN jsonb_build_object('corrected',true);
 ELSE RAISE EXCEPTION 'Unknown action.'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.rollcall_command(text,jsonb) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.rollcall_command(text,jsonb) TO authenticated;
CREATE FUNCTION public.rollcall_workspace(p_session uuid DEFAULT NULL,p_offset int DEFAULT 0) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r public.app_role; result jsonb; allowed boolean;
BEGIN
 IF u IS NULL THEN RAISE EXCEPTION 'Sign in to continue.'; END IF;
 SELECT role INTO r FROM public.user_roles WHERE user_id=u;
 IF p_session IS NOT NULL THEN
  SELECT EXISTS(SELECT 1 FROM public.sessions s JOIN public.classes c ON c.id=s.class_id WHERE s.id=p_session AND c.teacher_id=u) INTO allowed;
  IF NOT allowed THEN RAISE EXCEPTION 'Session not found or not yours.'; END IF;
 END IF;
 SELECT jsonb_build_object('user_id',u,'role',r,'passkey_count',(SELECT count(*) FROM public.passkeys WHERE user_id=u),
 'classes',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM(SELECT c.*,(SELECT count(*) FROM public.class_members m WHERE m.class_id=c.id) AS student_count FROM public.classes c WHERE c.teacher_id=u OR c.id IN(SELECT class_id FROM public.class_members WHERE student_id=u) ORDER BY c.created_at DESC,c.id LIMIT 100)x),'[]'::jsonb),
 'sessions',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM(SELECT s.*,c.name AS class_name,CASE WHEN c.teacher_id=u THEN sc.code ELSE NULL END AS code FROM public.sessions s JOIN public.classes c ON c.id=s.class_id JOIN public.session_codes sc ON sc.session_id=s.id WHERE c.teacher_id=u OR c.id IN(SELECT class_id FROM public.class_members WHERE student_id=u) ORDER BY s.opened_at DESC,s.id LIMIT 100)x),'[]'::jsonb),
 'history',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM(SELECT a.*,s.title,s.opened_at,s.closed_at,c.name AS class_name FROM public.attendance a JOIN public.sessions s ON s.id=a.session_id JOIN public.classes c ON c.id=s.class_id WHERE a.student_id=u ORDER BY s.opened_at DESC,s.id LIMIT 100 OFFSET greatest(0,p_offset))x),'[]'::jsonb),
 'history_count',(SELECT count(*) FROM public.attendance WHERE student_id=u),
 'totals',(SELECT jsonb_build_object('present',count(*) FILTER(WHERE status='present'),'late',count(*) FILTER(WHERE status='late'),'absent',count(*) FILTER(WHERE status='absent'),'pending',count(*) FILTER(WHERE status='pending')) FROM public.attendance WHERE student_id=u),
 'roster',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM(SELECT * FROM public.attendance WHERE session_id=p_session ORDER BY student_id LIMIT 100 OFFSET greatest(0,p_offset))x),'[]'::jsonb),
 'roster_count',(SELECT count(*) FROM public.attendance WHERE session_id=p_session),
 'roster_totals',(SELECT jsonb_build_object('present',count(*) FILTER(WHERE status='present'),'late',count(*) FILTER(WHERE status='late'),'absent',count(*) FILTER(WHERE status='absent'),'pending',count(*) FILTER(WHERE status='pending')) FROM public.attendance WHERE session_id=p_session),
 'audits',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM(SELECT * FROM public.attendance_audits WHERE session_id=p_session AND teacher_id=u ORDER BY created_at DESC,id LIMIT 100)x),'[]'::jsonb)) INTO result;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.rollcall_workspace(uuid,int) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.rollcall_workspace(uuid,int) TO authenticated;
ALTER PUBLICATION supabase_realtime ADD TABLE public.attendance;
ALTER PUBLICATION supabase_realtime ADD TABLE public.sessions;