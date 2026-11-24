import { route } from '../../src/deps.js';
import { handleInstallCreate, handleInstallDelete } from '../../src/handlers.js';

export const POST = route(handleInstallCreate);
export const DELETE = route(handleInstallDelete);
