// controllers/files.controller.js
const path = require('path');
const fs = require('fs');
const fileService = require('../services/file.service');
const multipartParser = require('../utils/multipartParser');
const logger = require('../utils/logger');

const uploadsDir = path.resolve(__dirname, '..', 'storage', 'uploads');

exports.uploadFile = async (req, res) => {
  try {
    const result = await multipartParser.parseSingleFile(req, uploadsDir);
    if (!result) {
      res.writeHead(400, { 'Content-Type': 'application/json' });
      return res.end(JSON.stringify({ error: 'No se recibió archivo en campo "file"' }));
    }

    const { id, path: filePath, originalName, mimetype } = result;

    await fileService.createPendingMeta(id, {
      id,
      originalName,
      filename: path.basename(filePath),
      mimetype,
      path: filePath,
      status: 'pending',
      uploadedAt: new Date().toISOString()
    });

    fileService.enqueueProcessing({ id, path: filePath, originalName, mimetype });

    res.writeHead(201, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ id, message: 'Archivo subido. Procesamiento en background.', taskId: id }));
  } catch (err) {
    logger.error('uploadFile error', err);
    res.writeHead(500, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: err.message }));
  }
};

exports.downloadFile = async (req, res, id) => {
  try {
    const meta = await fileService.getMeta(id);
    if (!meta) {
      res.writeHead(404, { 'Content-Type': 'application/json' });
      return res.end(JSON.stringify({ error: 'Archivo no encontrado' }));
    }
    const stat = fs.statSync(meta.path);
    res.writeHead(200, {
      'Content-Type': meta.mimetype || 'application/octet-stream',
      'Content-Length': stat.size,
      'Content-Disposition': `attachment; filename="${meta.originalName || id}"`
    });
    const read = fs.createReadStream(meta.path);
    read.pipe(res);
  } catch (err) {
    logger.error('downloadFile error', err);
    res.writeHead(500, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: err.message }));
  }
};

exports.getMeta = async (req, res, id) => {
  try {
    const meta = await fileService.getMeta(id);
    if (!meta) {
      res.writeHead(404, { 'Content-Type': 'application/json' });
      return res.end(JSON.stringify({ error: 'Metadato no encontrado' }));
    }
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify(meta));
  } catch (err) {
    logger.error('getMeta error', err);
    res.writeHead(500, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: err.message }));
  }
};

exports.getTaskStatus = async (req, res, id) => {
  try {
    const meta = await fileService.getMeta(id);
    if (!meta) {
      res.writeHead(404, { 'Content-Type': 'application/json' });
      return res.end(JSON.stringify({ error: 'Tarea no encontrada' }));
    }
    const out = { id, status: meta.status, uploadedAt: meta.uploadedAt, processedAt: meta.processedAt || null };
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify(out));
  } catch (err) {
    logger.error('getTaskStatus error', err);
    res.writeHead(500, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: err.message }));
  }
};

exports.listFiles = async (req, res) => {
  try {
    const list = await fileService.listAll();
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify(list));
  } catch (err) {
    logger.error('listFiles error', err);
    res.writeHead(500, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: err.message }));
  }
};

exports.health = (req, res) => {
  res.writeHead(200, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify({ status: 'ok', pid: process.pid, uptime: process.uptime() }));
};
