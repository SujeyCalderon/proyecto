const { randomUUID } = require('crypto');
const fs = require('fs');
const path = require('path');
const logger = require('./logger');

function parseContentType(header) {
  if (!header) return null;
  const m = header.split(';').map(s => s.trim());
  const boundaryPart = m.find(p => p.startsWith('boundary='));
  if (!boundaryPart) return null;
  return boundaryPart.replace('boundary=', '').replace(/^"|"$/g, '');
}

function parseSingleFile(req, uploadDir) {
  return new Promise((resolve, reject) => {
    const contentType = req.headers['content-type'];
    const boundaryString = parseContentType(contentType);
    if (!boundaryString) return reject(new Error('Content-Type no es multipart/form-data con boundary'));

    const boundary = Buffer.from('--' + boundaryString);
    const boundaryLast = Buffer.from('--' + boundaryString + '--');

    let buffer = Buffer.alloc(0);
    let fileStream = null;
    let fileId = null;
    let filePath = null;
    let originalName = null;
    let mimetype = null;
    let finished = false;
    let headerParsed = false;

    function safeWrite(chunk) {
      if (fileStream && !fileStream.destroyed) fileStream.write(chunk);
    }

    req.on('data', chunk => {
      buffer = Buffer.concat([buffer, chunk]);
      logger.debug(`[${process.pid}] Recibidos ${chunk.length} bytes, buffer: ${buffer.length}`);

      while (true) {
        if (!headerParsed) {
          const idx = buffer.indexOf(boundary);
          if (idx === -1) {
            if (buffer.length > 1e6) buffer = buffer.slice(-1e6);
            break;
          }
          buffer = buffer.slice(idx + boundary.length);
          if (buffer.slice(0, 2).toString() === '\r\n') buffer = buffer.slice(2);

          const headerEnd = buffer.indexOf(Buffer.from('\r\n\r\n'));
          if (headerEnd === -1) break;

          const headerPart = buffer.slice(0, headerEnd).toString('utf8');
          buffer = buffer.slice(headerEnd + 4);

          const headerLines = headerPart.split('\r\n').map(l => l.trim());
          let disposition = headerLines.find(l => l.toLowerCase().startsWith('content-disposition'));
          let contentTypeLine = headerLines.find(l => l.toLowerCase().startsWith('content-type'));
          if (!disposition) return reject(new Error('No Content-Disposition en parte multipart'));

          const nameMatch = disposition.match(/name="([^"]+)"/i);
          const filenameMatch = disposition.match(/filename="([^"]+)"/i);
          originalName = filenameMatch ? filenameMatch[1] : 'unknown';
          mimetype = contentTypeLine ? contentTypeLine.split(':')[1].trim() : 'application/octet-stream';

          fileId = randomUUID();
          filePath = path.join(uploadDir, fileId + path.extname(originalName));
          fileStream = fs.createWriteStream(filePath);

          headerParsed = true;
        }

        const boundaryIdx = buffer.indexOf(boundary);
        if (boundaryIdx === -1) {
          safeWrite(buffer);
          buffer = Buffer.alloc(0);
          break;
        }

        safeWrite(buffer.slice(0, boundaryIdx - 2)); // quitar CRLF
        buffer = buffer.slice(boundaryIdx);
        finished = true;
        fileStream.end();
        headerParsed = false;
        resolve({ id: fileId, path: filePath, originalName, mimetype });
        break;
      }
    });

    req.on('end', () => {
      if (!finished) resolve(null);
    });

    req.on('error', err => {
      logger.error('multipartParser error', err);
      reject(err);
    });
  });
}

module.exports = { parseSingleFile };
