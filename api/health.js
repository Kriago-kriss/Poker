// Vercel: проверка, что сервер и база на месте (/api/health).
import { healthHandler } from '../backend/http_handlers.js';

export default healthHandler;
