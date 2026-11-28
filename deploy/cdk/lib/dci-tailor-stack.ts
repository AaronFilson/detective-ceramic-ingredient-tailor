import { Duration, Stack, Tags, type StackProps } from 'aws-cdk-lib';
import {
  Effect,
  OpenIdConnectProvider,
  Policy,
  PolicyDocument,
  PolicyStatement,
  Role,
  User,
  WebIdentityPrincipal
} from 'aws-cdk-lib/aws-iam';
import { BlockPublicAccess, Bucket, BucketEncryption, HttpMethods } from 'aws-cdk-lib/aws-s3';
import { StringParameter } from 'aws-cdk-lib/aws-ssm';
import type { Construct, Node } from 'constructs';

export interface DciTailorSettings {
  readonly account: string;
  readonly region: string;
  readonly domain: string;
  readonly stagingDomain: string;
  readonly repository: string;
  readonly hostAppTagValue: string;
  readonly hostInstanceRoleName: string;
}

export const DCI_TAILOR_DEFAULTS: DciTailorSettings = {
  account: '724654236968',
  region: 'us-west-2',
  domain: 'dci-tailor.glazecalcapp.com',
  stagingDomain: 'dci-tailor-staging.glazecalcapp.com',
  repository: 'AaronFilson@14099435/detective-ceramic-ingredient-tailor@1473991730',
  hostAppTagValue: 'glazecalc',
  hostInstanceRoleName: 'glazecalc-instance'
};

const PATTERNS: Record<keyof DciTailorSettings, RegExp> = {
  account: /^\d{12}$/,
  region: /^[a-z]{2}(-[a-z]+)+-\d$/,
  domain: /^([a-z0-9-]+\.)+[a-z]{2,}$/,
  stagingDomain: /^([a-z0-9-]+\.)+[a-z]{2,}$/,
  repository: /^[A-Za-z0-9_.-]+(@\d+)?\/[A-Za-z0-9_.-]+(@\d+)?$/,
  hostAppTagValue: /^[A-Za-z0-9_.-]+$/,
  hostInstanceRoleName: /^[A-Za-z0-9+=,.@_-]+$/
};

export function readDciTailorSettings(node: Node): DciTailorSettings {
  const read = <K extends keyof DciTailorSettings>(key: K): string => {
    const given: unknown = node.tryGetContext(key);
    const value = given === undefined ? DCI_TAILOR_DEFAULTS[key] : String(given);
    const pattern = PATTERNS[key];
    if (!pattern.test(value)) {
      throw new Error(`Context ${key} must match ${pattern}, got ${JSON.stringify(given)}.`);
    }
    return value;
  };

  return {
    account: read('account'),
    region: read('region'),
    domain: read('domain'),
    stagingDomain: read('stagingDomain'),
    repository: read('repository'),
    hostAppTagValue: read('hostAppTagValue'),
    hostInstanceRoleName: read('hostInstanceRoleName')
  };
}

export interface DciTailorStackProps extends StackProps {
  readonly settings?: DciTailorSettings;
}

const GITHUB_ISSUER = 'token.actions.githubusercontent.com';
const STS_AUDIENCE = 'sts.amazonaws.com';

export class DciTailorStack extends Stack {
  readonly storageBucket: Bucket;
  readonly storageUser: User;
  readonly bucketParameter: StringParameter;
  readonly stagingStorageBucket: Bucket;
  readonly stagingStorageUser: User;
  readonly stagingBucketParameter: StringParameter;
  readonly hostBackupPolicy: Policy;
  readonly deployRole: Role;

  constructor(scope: Construct, id: string, props: DciTailorStackProps = {}) {
    super(scope, id, props);

    const settings = props.settings ?? readDciTailorSettings(this.node);
    const { account, region, domain, stagingDomain, repository, hostAppTagValue, hostInstanceRoleName } = settings;

    // 1. Private encrypted S3 bucket for production ActiveStorage photos/variants and nightly PostGIS dumps.
    this.storageBucket = new Bucket(this, 'StorageBucket', {
      bucketName: `dci-tailor-storage-${account}`,
      blockPublicAccess: BlockPublicAccess.BLOCK_ALL,
      encryption: BucketEncryption.S3_MANAGED,
      enforceSSL: true,
      cors: [
        {
          allowedMethods: [HttpMethods.GET, HttpMethods.HEAD, HttpMethods.PUT, HttpMethods.POST],
          allowedOrigins: [`https://${domain}`],
          allowedHeaders: ['*'],
          exposedHeaders: ['ETag'],
          maxAge: 3600
        }
      ],
      lifecycleRules: [
        {
          id: 'expire-pgdumps',
          prefix: 'pgdump/',
          expiration: Duration.days(30)
        },
        {
          id: 'abort-incomplete-multipart',
          abortIncompleteMultipartUploadAfter: Duration.days(2)
        }
      ]
    });

    // 2. Least-privilege IAM user for production container ActiveStorage (IMDSv2 hop-limit = 1),
    //    with an explicit Deny on pgdump/* so web container credentials can never read or delete backups.
    this.storageUser = new User(this, 'StorageUser', {
      userName: 'dci-tailor-storage'
    });
    this.storageUser.attachInlinePolicy(
      new PolicyStatementToInlinePolicy(this, 'StorageUserPolicy', 'dci-tailor-s3-storage', [
        new PolicyStatement({
          sid: 'ReadWriteDeleteStorageObjects',
          actions: ['s3:GetObject', 's3:PutObject', 's3:DeleteObject'],
          resources: [this.storageBucket.arnForObjects('*')]
        }),
        new PolicyStatement({
          sid: 'ListStorageBucket',
          actions: ['s3:ListBucket'],
          resources: [this.storageBucket.bucketArn]
        }),
        new PolicyStatement({
          sid: 'DenyPgdumpBackupAccess',
          effect: Effect.DENY,
          actions: ['s3:*'],
          resources: [this.storageBucket.arnForObjects('pgdump/*')]
        })
      ]).policy
    );

    // 3. SSM Parameter Store entry naming the production storage/backup bucket.
    this.bucketParameter = new StringParameter(this, 'StorageBucketParameter', {
      parameterName: '/dci-tailor/storage-bucket',
      stringValue: this.storageBucket.bucketName
    });

    // 4. Dedicated staging S3 bucket with 14-day whole-bucket lifecycle expiration and isolated IAM user.
    this.stagingStorageBucket = new Bucket(this, 'StagingStorageBucket', {
      bucketName: `dci-tailor-staging-storage-${account}`,
      blockPublicAccess: BlockPublicAccess.BLOCK_ALL,
      encryption: BucketEncryption.S3_MANAGED,
      enforceSSL: true,
      cors: [
        {
          allowedMethods: [HttpMethods.GET, HttpMethods.HEAD, HttpMethods.PUT, HttpMethods.POST],
          allowedOrigins: [`https://${stagingDomain}`],
          allowedHeaders: ['*'],
          exposedHeaders: ['ETag'],
          maxAge: 3600
        }
      ],
      lifecycleRules: [
        {
          id: 'expire-staging-objects',
          expiration: Duration.days(14)
        },
        {
          id: 'abort-incomplete-multipart',
          abortIncompleteMultipartUploadAfter: Duration.days(2)
        }
      ]
    });

    this.stagingStorageUser = new User(this, 'StagingStorageUser', {
      userName: 'dci-tailor-staging-storage'
    });
    this.stagingStorageUser.attachInlinePolicy(
      new PolicyStatementToInlinePolicy(
        this,
        'StagingStorageUserPolicy',
        'dci-tailor-staging-s3-storage',
        [
          new PolicyStatement({
            sid: 'ReadWriteDeleteStagingStorageObjects',
            actions: ['s3:GetObject', 's3:PutObject', 's3:DeleteObject'],
            resources: [this.stagingStorageBucket.arnForObjects('*')]
          }),
          new PolicyStatement({
            sid: 'ListStagingStorageBucket',
            actions: ['s3:ListBucket'],
            resources: [this.stagingStorageBucket.bucketArn]
          })
        ]
      ).policy
    );

    this.stagingBucketParameter = new StringParameter(this, 'StagingStorageBucketParameter', {
      parameterName: '/dci-tailor/staging/storage-bucket',
      stringValue: this.stagingStorageBucket.bucketName
    });

    // 5. Least-privilege backup/restore policy attached to the shared EC2 instance role (`glazecalc-instance`)
    //    so host-level `backup-postgres.sh` and `pg_restore` can read `/dci-tailor/storage-bucket` and `pgdump/*`.
    const hostInstanceRole = Role.fromRoleName(this, 'HostInstanceRole', hostInstanceRoleName);
    this.hostBackupPolicy = new Policy(this, 'HostBackupPolicy', {
      policyName: 'dci-tailor-host-backup',
      roles: [hostInstanceRole],
      statements: [
        new PolicyStatement({
          sid: 'ReadStorageBucketParameter',
          actions: ['ssm:GetParameter'],
          resources: [this.bucketParameter.parameterArn]
        }),
        new PolicyStatement({
          sid: 'WriteAndRestorePgdumpBackups',
          actions: ['s3:PutObject', 's3:GetObject'],
          resources: [this.storageBucket.arnForObjects('pgdump/*')]
        }),
        new PolicyStatement({
          sid: 'ListPgdumpBackups',
          actions: ['s3:ListBucket'],
          resources: [this.storageBucket.bucketArn],
          conditions: {
            StringLike: {
              's3:prefix': 'pgdump/*'
            }
          }
        })
      ]
    });

    // 6. GitHub Actions OIDC deploy role referencing the account's existing GitHub OIDC provider
    //    (created by glazecalc-access), restricted strictly to the production and staging GitHub Environments.
    const githubOidc = OpenIdConnectProvider.fromOpenIdConnectProviderArn(
      this,
      'GitHubOidcProvider',
      `arn:aws:iam::${account}:oidc-provider/${GITHUB_ISSUER}`
    );

    this.deployRole = new Role(this, 'DeployRole', {
      roleName: 'dci-tailor-deploy',
      assumedBy: new WebIdentityPrincipal(githubOidc.openIdConnectProviderArn, {
        StringEquals: {
          [`${GITHUB_ISSUER}:aud`]: STS_AUDIENCE,
          [`${GITHUB_ISSUER}:sub`]: [
            `repo:${repository}:environment:production`,
            `repo:${repository}:environment:staging`
          ]
        }
      }),
      inlinePolicies: {
        'dci-tailor-ssm-deploy': new PolicyDocument({
          statements: [
            new PolicyStatement({
              sid: 'StartSsmSessionOnHostInstance',
              actions: ['ssm:StartSession'],
              resources: [`arn:aws:ec2:${region}:${account}:instance/*`],
              conditions: {
                StringEquals: {
                  'ssm:resourceTag/app': hostAppTagValue
                }
              }
            }),
            new PolicyStatement({
              sid: 'AllowSsmSshDocument',
              actions: ['ssm:StartSession'],
              resources: [`arn:aws:ssm:${region}::document/AWS-StartSSHSession`]
            }),
            new PolicyStatement({
              sid: 'ManageOwnSsmSessions',
              actions: ['ssm:TerminateSession', 'ssm:ResumeSession'],
              resources: [`arn:aws:ssm:${region}:${account}:session/\${aws:userid}-*`]
            }),
            new PolicyStatement({
              sid: 'DescribeHostInstances',
              actions: ['ec2:DescribeInstances', 'ssm:DescribeInstanceInformation'],
              resources: ['*']
            }),
            new PolicyStatement({
              sid: 'ReadDciTailorSsmSecrets',
              actions: ['ssm:GetParameter', 'ssm:GetParameters', 'ssm:GetParametersByPath'],
              resources: [
                `arn:aws:ssm:${region}:${account}:parameter/dci-tailor`,
                `arn:aws:ssm:${region}:${account}:parameter/dci-tailor/*`
              ]
            })
          ]
        })
      }
    });

    Tags.of(this).add('service', 'dci-tailor');
  }
}

class PolicyStatementToInlinePolicy {
  readonly policy: Policy;

  constructor(scope: Construct, id: string, policyName: string, statements: PolicyStatement[]) {
    this.policy = new Policy(scope, id, {
      policyName,
      statements
    });
  }
}
