// Run inside the Infisical pod with the controller credential on stdin.
// A newly created service credential goes only to its target's protected stdin.
const fs = require('node:fs');
const crypto = require('node:crypto');
const token = fs.readFileSync(0, 'utf8').trim();
const environment = 'prod';
async function api(path, body) {
  const result = await fetch('http://127.0.0.1:8080/api/' + path, {
    method: body ? 'POST' : 'GET',
    headers: {Authorization:'Bearer ' + token,'Content-Type':'application/json'},
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(10000),
  });
  if (!result.ok) throw new Error('HTTP ' + result.status);
  return result.json();
}

async function main(target) {
  if (!['dashboard','migration','minio'].includes(target) || !token || token.length<24)
    throw new Error('Invalid input');
  const matches = (await api('v1/workspace')).workspaces.filter(w=>w.slug==='book-factory');
  if (matches.length!==1) throw new Error('Project mismatch');
  const projectId=matches[0].id;
  const secretPath=target==='migration'?'/migration':'/';
  if (target==='migration') {
    const result=await api('v2/folders?'+new URLSearchParams({projectId,environment,path:'/'}));
    if (!result.folders.some(f=>f.name==='migration')) {
      await api('v2/folders',{projectId,environment,path:'/',name:'migration'});
    }
  }
  const inventory=await api('v4/secrets?'+new URLSearchParams({projectId,environment,secretPath,viewSecretValue:'false'}));
  const names=new Set(inventory.secrets.map(s=>s.secretKey));
  const keys={dashboard:['OPERATOR_TOKEN','VIEWER_TOKEN','N8N_WEBHOOK_SECRET'],migration:['MIGRATOR_PASSWORD'],minio:['MINIO_SECRET_KEY']};
  for (const key of keys[target]) {
    if (names.has(key)) {
      if (target==='dashboard') continue;
      throw new Error('Existing credential requires verification');
    }
    if (target!=='dashboard' && (process.stdout.isTTY || process.env.BOOK_FACTORY_PROTECTED_PIPE!=='1'))
      throw new Error('Missing protected pipe');
    const secretValue=crypto.randomBytes(20).toString('hex');
    await api('v4/secrets/'+key,{projectId,environment,secretPath,secretValue,type:'shared'});
    if (target!=='dashboard') process.stdout.write(secretValue+'\n');
  }
}
main(process.argv.at(-1)).catch(e=>{
  console.error('Book Factory provisioning stopped',/^HTTP [0-9]{3}$/.test(e.message)?e.message:'Check prerequisites and existing keys');
  process.exitCode=1;
});
