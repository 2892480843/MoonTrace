self.onmessage = ({data:{id,action,args}}) => {
  try {
    const value = JSON.parse(exports[action](...args));
    self.postMessage({id, value, error:value.error});
  } catch (err) {
    self.postMessage({id, error:err.message || '无法解析文件'});
  }
};
