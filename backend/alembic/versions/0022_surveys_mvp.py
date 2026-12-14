"""Context surveys; no historical grants or trial dates are fabricated."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision = '0022_surveys_mvp'
down_revision = '0021_analytics_p0'
branch_labels = None
depends_on = None


def upgrade():
    op.bulk_insert(sa.table('analytics_collection',sa.column('event_name',sa.String())),
        [{'event_name':f'survey_{kind}'} for kind in ('eligible','invited','shown','opened','snoozed','dismissed','completed','reward_granted')])
    op.add_column('users', sa.Column('trial_ends_at', sa.DateTime(timezone=True)))
    op.create_table('survey_campaign_states', sa.Column('campaign_code', sa.String(60), primary_key=True),
        sa.Column('enabled', sa.Boolean(), nullable=False, server_default=sa.false()))
    op.create_table('survey_visits', sa.Column('user_id', sa.Integer(), sa.ForeignKey('users.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('current_at', sa.DateTime(timezone=True), nullable=False), sa.Column('previous_at', sa.DateTime(timezone=True)),
        sa.Column('visit_key', sa.String(64), nullable=False), sa.Column('return_detected_at', sa.DateTime(timezone=True)),
        sa.Column('return_previous_at', sa.DateTime(timezone=True)), sa.Column('return_basis', sa.String(30)))
    op.create_table('survey_invitations', sa.Column('id', sa.Integer(), primary_key=True),
        sa.Column('user_id', sa.Integer(), sa.ForeignKey('users.id', ondelete='CASCADE'), nullable=False),
        sa.Column('campaign_code', sa.String(60), nullable=False), sa.Column('campaign_version', sa.Integer(), nullable=False),
        sa.Column('status', sa.String(20), nullable=False), sa.Column('eligibility_basis', sa.String(30), nullable=False),
        sa.Column('reward_days', sa.Integer(), nullable=False), sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        *[sa.Column(n, sa.DateTime(timezone=True)) for n in ('first_shown_at','last_shown_at','opened_at','snoozed_until','dismissed_at','completed_at')],
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('show_count', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('snooze_count', sa.Integer(), nullable=False, server_default='0'),
        sa.UniqueConstraint('user_id','campaign_code'), sa.CheckConstraint('reward_days > 0 AND reward_days <= 3'),
        sa.CheckConstraint('show_count >= 0 AND show_count <= 2'))
    op.create_table('survey_responses', sa.Column('id', sa.Integer(), primary_key=True),
        sa.Column('invitation_id', sa.Integer(), sa.ForeignKey('survey_invitations.id', ondelete='CASCADE'), nullable=False, unique=True),
        sa.Column('user_id', sa.Integer(), sa.ForeignKey('users.id', ondelete='CASCADE'), nullable=False),
        sa.Column('campaign_code', sa.String(60), nullable=False), sa.Column('campaign_version', sa.Integer(), nullable=False),
        sa.Column('answers', sa.JSON().with_variant(postgresql.JSONB(), 'postgresql'), nullable=False),
        sa.Column('comment', sa.Text()), sa.Column('comment_deleted_at', sa.DateTime(timezone=True)),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False))
    op.create_table('survey_rewards', sa.Column('id', sa.Integer(), primary_key=True),
        sa.Column('user_id', sa.Integer(), sa.ForeignKey('users.id', ondelete='CASCADE'), nullable=False),
        sa.Column('invitation_id', sa.Integer(), sa.ForeignKey('survey_invitations.id', ondelete='CASCADE'), nullable=False, unique=True),
        sa.Column('campaign_code', sa.String(60), nullable=False), sa.Column('reward_days', sa.Integer(), nullable=False),
        sa.Column('previous_premium_until', sa.DateTime(timezone=True)), sa.Column('new_premium_until', sa.DateTime(timezone=True)),
        sa.Column('granted_at', sa.DateTime(timezone=True), nullable=False), sa.Column('source', sa.String(30), nullable=False),
        sa.UniqueConstraint('user_id','campaign_code'), sa.CheckConstraint('reward_days > 0 AND reward_days <= 3'))
    for table, names in {'survey_invitations': ('user_id','expires_at','completed_at'),
                         'survey_responses': ('user_id','created_at'), 'survey_rewards': ('user_id',)}.items():
        for name in names: op.create_index(f'ix_{table}_{name}', table, [name])


def downgrade():
    op.execute("DELETE FROM analytics_collection WHERE event_name LIKE 'survey_%'")
    for name in ('survey_rewards','survey_responses','survey_invitations','survey_visits','survey_campaign_states'):
        op.drop_table(name)
    op.drop_column('users','trial_ends_at')
