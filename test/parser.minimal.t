  $ PATH=${TESTDIR}/..:$PATH

  $ parser_test.py ${TESTDIR}/minimal.ll
  [Function(type=FunctionType(return_type=IntegerType(bits=32),
                              parameter_types=[],
                              variable_arguments=False),
            name='foobar',
            uses=[],
            operands=[],
            arguments=[],
            basic_blocks=[BasicBlock(type=label(),
                                     name=None,
                                     uses=[],
                                     parent=None,
                                     instructions=[Return(type=void(),
                                                          name=None,
                                                          uses=[],
                                                          operands=[IntegerConstant(type=IntegerType(bits=32),
                                                                                    name=None,
                                                                                    uses=[Use(user=...,
                                                                                              index=0)],
                                                                                    operands=[],
                                                                                    value=0)],
                                                          parent=None)],
                                     predecessors=[],
                                     successors=[])])]

