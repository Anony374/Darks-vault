const main=document.querySelector('main'),msg=document.querySelector('#msg'),tools=document.querySelector('#tools')
let token='',selected=null,busy=false,resolveBio
const esc=x=>String(x??'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const date=x=>x?new Date(x).toLocaleString():'—'
const button=(label,act='',id='')=>'<button '+(act?'type="button" class="alt" data-do="'+act+'" data-id="'+esc(id)+'"':'')+'>'+label+'</button>'
const field=(name,label,type='text',attrs='')=>'<label>'+label+'<input required name="'+name+'" type="'+type+'" '+attrs+'></label>'
const form=(cmd,html,label)=>'<form data-cmd="'+cmd+'">'+html+button(label)+'</form>'
const box=(title,content)=>'<section><h2>'+title+'</h2>'+content+'</section>'
function auth(create=true){
 token='';selected=null;tools.innerHTML=''
 main.innerHTML='<section><b>STUDENT & TEACHER ACCESS</b><h1>'+(create?'Create your account':'Welcome back')+'</h1><p>'+(create?'Confirm your email, then choose your role.':'Sign in to view your classes.')+'</p>'+
 form(create?'signup':'login',field('email','Email','email','autocomplete="email"')+field('password','Password','password','minlength="8" placeholder="8+ characters" autocomplete="'+(create?'new':'current')+'-password"'),create?'Create account':'Sign in')+
 button(create?'Already registered? Sign in':'Create an account',create?'login':'signup')+'</section>'
}
async function post(path,data){
 const headers={apikey:key,'Content-Type':'application/json'}
 if(token)headers.Authorization='Bearer '+token
 const r=await fetch(base+path,{method:'POST',headers,body:JSON.stringify(data)})
 const x=await r.json().catch(()=>({}))
 if(!r.ok){if(r.status===401&&token)auth(false);throw Error(x.msg||x.message||x.error_description||'Request failed. Please try again.')}
 return x
}
const rpc=(name,data)=>post('/rest/v1/rpc/rollcall_'+name,data)
async function refresh(){
 let w=await rpc('workspace',{p_session:selected})
 tools.innerHTML=button('Sign out','logout')
 if(!w.role){main.innerHTML=box('Choose your permanent role',form('onboard','<select name="role"><option value="student">Student</option><option value="teacher">Teacher</option></select>','Continue'));return}
 const t=w.role==='teacher'
 let html='<nav><h1>'+ (t?'Teaching':'My attendance')+'</h1><div>'+button('Refresh','refresh')+'</div></nav>'
 if(!t)html+='<p>Student ID · '+esc(w.user_id)+'</p>'+box('Record attendance',form('attend',field('code','Session code','text','maxlength="6" minlength="6" autocapitalize="characters"')+'<select name="action"><option value="in">Check in</option><option value="out">Check out</option></select>'+(window.Phone?'<label><input type="checkbox" name="bio" checked> Confirm with phone biometrics</label><p>Optional local check on Android 9+. Your school records account attendance.</p>':''),'Submit attendance'))
 if(t&&selected){
 while(w.roster.length<w.roster_count){let more=await rpc('workspace',{p_session:selected,p_offset:w.roster.length});if(!more.roster.length)break;w.roster.push(...more.roster)}
 html+=box('Roster · '+esc(w.sessions.find(s=>s.id===selected)?.title),button('Back','back')+(w.roster.map(a=>'<article>'+esc(a.student_id)+'<br><b>'+esc(a.status)+'</b><br>In '+date(a.checked_in_at)+'<br>Out '+date(a.checked_out_at)+
 '<details><summary>Correct record</summary>'+form('correct','<input type=hidden name=student_id value="'+esc(a.student_id)+'"><select name=status><option>present</option><option>absent</option><option>late</option></select>'+field('reason','Reason','text','minlength=3'),'Save correction')+'</details></article>').join('')||'No enrolled students.'))
 }else{
 html+=box(t?'Create class':'Join class',t?form('create_class',field('name','Class name','text','maxlength=80'),'Create class'):form('join_class',field('code','Class code from your teacher'),'Join class'))
 html+=box('My classes',w.classes.map(c=>'<article><strong>'+esc(c.name)+'</strong>'+(t?'<p>Join code <code>'+esc(c.join_code)+'</code> · '+c.student_count+' enrolled</p><details><summary>Start session</summary>'+form('open_session','<input type=hidden name=class_id value="'+esc(c.id)+'">'+field('title','Session title')+field('late_minutes','Late after (minutes)','number','min=0 max=120 value=10')+field('expiry_minutes','Code expires after (minutes)','number','min=1 max=240 value=90'),'Open session')+'</details>':'')+'</article>').join('')||'No classes yet.')
 html+=box(t?'Sessions':'Recent records',(t?w.sessions:w.history).map(s=>'<article><strong>'+esc(s.class_name)+' · '+esc(s.title)+'</strong><br>'+date(s.opened_at)+(t?((s.closed_at?'<p>Closed</p>':'<p>Session code <code>'+esc(s.code)+'</code><br>Expires '+date(s.code_expires_at)+'</p>')+button('View roster','roster',s.id)+(s.closed_at?'':button('Close session','close',s.id))):'<br><b>'+esc(s.status)+'</b><br>In '+date(s.checked_in_at)+'<br>Out '+date(s.checked_out_at))+'</article>').join('')||'No records yet.')
 }
 main.innerHTML=html
}
function confirmed(ok){if(resolveBio)resolveBio(ok);resolveBio=null}
async function run(cmd,d={}){
 if(busy)return
 busy=true;msg.textContent='Working…'
 try{
 let note=''
 if(cmd==='signup'||cmd==='login'){
 let x=await post('/auth/v1/'+(cmd==='signup'?'signup':'token?grant_type=password'),d)
 if(!x.access_token){auth(false);msg.textContent='Check your email for a confirmation link, then come back and sign in.';return}
 token=x.access_token
 }else if(cmd==='logout'){try{await post('/auth/v1/logout',{})}finally{auth(false);msg.textContent=''}return}
 else if(cmd==='roster')selected=d.id
 else if(cmd==='back')selected=null
 else if(cmd!=='refresh'){
 if(cmd==='attend'&&d.bio){delete d.bio;if(!await new Promise(resolve=>{resolveBio=resolve;Phone.verify()}))throw Error('Biometric check canceled or unavailable. You can uncheck it and use your account.')}
 if(cmd==='correct')d.session_id=selected
 await rpc('command',{p_command:cmd,p_data:d});note=cmd==='attend'?'Attendance saved.':'Saved.'
 }
 await refresh();msg.textContent=note
 }catch(e){msg.textContent=e.message}
 finally{busy=false;window.scrollTo(0,0)}
}
document.onsubmit=e=>{e.preventDefault();run(e.target.dataset.cmd,Object.fromEntries(new FormData(e.target)))}
document.onclick=e=>{
 const {do:action,id}=e.target.dataset;if(!action||busy)return
 if(['login','signup'].includes(action)){msg.textContent='';auth(action==='signup')}
 else if(action==='close'){if(confirm('Close session and mark pending students absent?'))run('close_session',{session_id:id})}
 else run(action,{id})
}
auth()
