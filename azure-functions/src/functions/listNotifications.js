const { app } = require('@azure/functions');
const { findUserById, listNotifications } = require('../db');
const { verifyToken } = require('../auth');

app.http('listNotifications', {
  methods: ['GET'],
  authLevel: 'anonymous',
  route: 'notifications',
  handler: async (request, context) => {
    try {
      const payload = verifyToken(request.headers.get('authorization'));
      if (!payload) {
        return { status: 401, jsonBody: { error: 'Missing or invalid token' } };
      }

      const user = await findUserById(payload.sub);
      if (!user) {
        return { status: 404, jsonBody: { error: 'User not found' } };
      }

      const notifications = await listNotifications(user.email);
      return { status: 200, jsonBody: notifications };
    } catch (err) {
      context.error('Failed to list notifications:', err);
      return { status: 500, jsonBody: { error: 'Failed to list notifications' } };
    }
  },
});
