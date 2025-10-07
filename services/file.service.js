// services/file.service.js
const metaStore = require('../utils/metaStore');
const WorkerPool = require('../workers/workerPool');

const pool = new WorkerPool(2); 

async function createPendingMeta(id, info) {
  await metaStore.saveMeta(id, info);
}

async function enqueueProcessing(task) {
  const { id } = task;
  await metaStore.updateMetaField(id, { status: 'processing', processingStartedAt: new Date().toISOString() });
  pool.run(task)
    .then(async result => {
      await metaStore.updateMetaField(id, { status: 'done', processedAt: new Date().toISOString(), result });
    })
    .catch(async err => {
      await metaStore.updateMetaField(id, { status: 'error', error: err.message });
    });
}

async function getMeta(id) {
  return await metaStore.readMeta(id);
}

async function listAll() {
  return await metaStore.listAllMeta();
}

module.exports = {
  createPendingMeta,
  enqueueProcessing,
  getMeta,
  listAll
};
