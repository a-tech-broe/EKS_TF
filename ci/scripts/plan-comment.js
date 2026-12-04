// Creates or updates one PR comment per layer with that layer's Terraform plan.
// Called from actions/github-script:
//   await require('./ci/scripts/plan-comment.js')({ github, context }, { layer, dir, summary, skipped })
const fs = require('fs');
const path = require('path');

module.exports = async ({ github, context }, { layer, dir, summary, skipped }) => {
  const marker = `<!-- terraform-plan:${layer} -->`;
  let body;

  if (skipped === 'true') {
    body = [marker, `### Plan: \`${layer}\``, '_Skipped: an upstream layer is not deployed yet. It is planned and applied in order during deploy._'].join('\n');
  } else {
    let plan = fs.readFileSync(path.join(dir, 'plan.txt'), 'utf8');
    const max = 60000;
    if (plan.length > max) plan = plan.slice(0, max) + '\n... (truncated; see the job log for the full plan)';
    body = [
      marker,
      `### Plan: \`${layer}\``,
      `**${summary}**`,
      '',
      '<details><summary>Show plan</summary>',
      '',
      '```hcl',
      plan,
      '```',
      '</details>',
      '',
      `_Commit ${context.sha.slice(0, 7)} · [run](${context.serverUrl}/${context.repo.owner}/${context.repo.repo}/actions/runs/${context.runId})_`,
    ].join('\n');
  }

  const comments = await github.paginate(github.rest.issues.listComments, {
    ...context.repo,
    issue_number: context.issue.number,
    per_page: 100,
  });
  const existing = comments.find((c) => c.body && c.body.includes(marker));
  if (existing) {
    await github.rest.issues.updateComment({ ...context.repo, comment_id: existing.id, body });
  } else {
    await github.rest.issues.createComment({ ...context.repo, issue_number: context.issue.number, body });
  }
};
