import {useEffect,useState} from 'react';
type Asset={id:string;original_filename:string;original_url:string;deleted_at?:string};
type FolderTree={id:string;group_id:string;name:string;folder_count:number;asset_count:number;deleted_at:string|null};
export default function TrashPage({token}:{token:string}){
 const [items,setItems]=useState<Asset[]>([]),[folders,setFolders]=useState<FolderTree[]>([]),[message,setMessage]=useState('');
 async function load(){const headers={Authorization:`Bearer ${token}`};const [assetsResponse,foldersResponse]=await Promise.all([fetch('/api/v1/trash',{headers}),fetch('/api/v1/folders/trash',{headers})]);if(assetsResponse.ok)setItems((await assetsResponse.json()).items);if(foldersResponse.ok)setFolders((await foldersResponse.json()).items)}
 useEffect(()=>{void load()},[token]);
 async function restoreAsset(asset:Asset){const response=await fetch(`/api/v1/assets/${asset.id}/restore`,{method:'POST',headers:{Authorization:`Bearer ${token}`}});if(response.ok){setMessage(`${asset.original_filename} restored`);await load()}else setMessage('Image restore failed')}
 async function restoreFolder(folder:FolderTree){const response=await fetch(`/api/v1/folders/trash/${folder.group_id}/restore`,{method:'POST',headers:{Authorization:`Bearer ${token}`}});if(response.ok){const counts=await response.json();setMessage(`${counts.folders_restored} folders and ${counts.assets_restored} images restored`);await load()}else{const body=await response.json().catch(()=>({}));setMessage(body.detail||'Folder restore failed')}}
 return <section className="panel"><h1>Trash</h1><p>Deleted images and folder trees can be restored. Original URLs are retained.</p>{message&&<p role="status">{message}</p>}
  <h2>Folder trees</h2>{folders.map(folder=><div className="recent-row" key={folder.group_id}><span aria-hidden="true">▰</span><strong>{folder.name}</strong><small>{folder.folder_count} folders · {folder.asset_count} images</small><button onClick={()=>void restoreFolder(folder)}>Restore tree</button></div>)}{!folders.length&&<p>No deleted folder trees.</p>}
  <h2>Images</h2>{items.map(asset=><div className="recent-row" key={asset.id}><img src={asset.original_url} alt=""/><strong>{asset.original_filename}</strong><button onClick={()=>void restoreAsset(asset)}>Restore</button></div>)}{!items.length&&<p>No individually deleted images.</p>}
 </section>
}
